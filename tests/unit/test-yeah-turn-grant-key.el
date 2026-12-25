;;; test-yeah-turn-grant-key.el --- a grant covers the next command -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:

;; A grant is about the thing the tool touches and not about the words
;; of one call.  The phone walk of 2026-12-24 chose `always' for Bash
;; and the next command asked again: the kernel named the resource of a
;; call by its first argument, and the first argument of `bash' is the
;; command.  The tests of the walk built the request by hand with one
;; resource and could not see it.  These run the real kernel, with a
;; FAKE transport and the real answerer of the attached placement; no
;; network is touched.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'json)
(require 'yeah-session)
(require 'yeah-turn)
(require 'yeah-tools)
(require 'yeah-approval)
(require 'yeah-builtins)
(require 'yeah-product)

(defun yeah-turn-grant-key--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents
     (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(defun yeah-turn-grant-key--run-two-commands (root session answer)
  "Run two Bash commands in SESSION under ROOT; the view answers ANSWER.
Return a plist of `:asks' -- how many questions the view received --
and `:records' -- the journal of the session."
  (let* ((asks 0)
         (calls 0)
        (transport
         (lambda (_prompt callback)
           (setq calls (1+ calls))
           (if (> calls 2)
               (funcall callback "done")
             (let ((command (if (= calls 1) "printf one" "printf two")))
               (funcall callback
                        (list 'tool-call
                              (list (list :name "bash")
                                    (list command)
                                    (lambda (_value)
                                      (funcall callback
                                               "the command answered")))))))))
        ;; the answerer the attached placement builds: the profile, and
        ;; the person behind it
        (answerer
         (yeah-approval-profile-answerer
          "build"
          (yeah-approval-async #'yeah-product--person-answerer-async))))
    (cl-letf (((symbol-function 'yeah-approval-answer-async)
               (lambda (_request continue &optional _deadline)
                 ;; the view answers the way its callback does: a decision
                 (setq asks (1+ asks))
                 (funcall continue (list :effect :allow :reply answer)))))
      (let ((turn (yeah-turn-run session "run the commands"
                                 transport answerer)))
        (cl-loop until (yeah-turn-done turn) do (sit-for 0.05))))
    (list :asks asks
          :records (yeah-turn-grant-key--records root
                                                 (plist-get session :id)))))

(defmacro yeah-turn-grant-key--with-home (root home &rest body)
  "Run BODY with the project at ROOT, the rules of the user under HOME."
  (declare (indent 2))
  `(let ((yeah-perm-config-home ,home)
         (default-directory (file-name-as-directory ,root)))
     (cl-letf (((symbol-function 'project-current)
                (lambda (&rest _) nil)))
       (yeah-perm-rules-reset-for-test)
       (unwind-protect
           (progn ,@body)
         (yeah-perm-rules-reset-for-test)))))

(ert-deftest yeah-turn-bash-grant-covers-the-next-command ()
  "One answer for Bash allows the next command, and the journal says why.
The first command asks the person.  The answer `global' is written as a
rule about the shell, and the second command -- other words, the same
tool -- is answered by the standing rules: the view is opened once."
  (let* ((root (make-temp-file "yeah-grant-key" t))
         (home (make-temp-file "yeah-grant-key-home" t))
         (session (yeah-session-open "grant-session" root))
         (run nil)
         (autos nil))
    (yeah-turn-grant-key--with-home root home
      (setq run (yeah-turn-grant-key--run-two-commands root session :global))
      (should (= 1 (plist-get run :asks)))
      (setq autos (cl-remove-if-not
                   (lambda (record)
                     (equal (plist-get record :type) "permission-auto"))
                   (plist-get run :records)))
      (should (= 1 (length autos)))
      (should (equal "bash" (plist-get (car autos) :action)))
      (should (equal "shell" (plist-get (car autos) :resource)))
      (should (string-match-p "standing rules"
                              (or (plist-get (car autos) :reason) "")))
      ;; the rule stands in the file of the user, about the shell
      (should (equal '((:action "bash" :resource "shell" :effect allow
                        :scope :global))
                     (yeah-perm--read-rules-file
                      (yeah-perm--user-rules-file)))))))

(ert-deftest yeah-turn-bash-project-grant-stays-in-the-project ()
  "The answer `project' is written into the file of the project.
The rule is about the shell of that project and lives in its `.yeah'
directory; the file of the user is not written."
  (let* ((root (make-temp-file "yeah-grant-project" t))
         (home (make-temp-file "yeah-grant-project-home" t))
         (session (yeah-session-open "grant-session" root))
         (run nil))
    (yeah-turn-grant-key--with-home root home
      (setq run (yeah-turn-grant-key--run-two-commands root session :project))
      (should (= 1 (plist-get run :asks)))
      (should (equal '((:action "bash" :resource "shell" :effect allow
                        :scope :project))
                     (yeah-perm--read-rules-file
                      (expand-file-name ".yeah/rules.json" root))))
      (should-not (file-exists-p (yeah-perm--user-rules-file))))))

(ert-deftest yeah-turn-resource-names-the-thing-the-tool-touches ()
  "The resource of a call is the path it names or the thing its tool declares."
  (yeah-tools-names)
  ;; a call about a file is matched by the file
  (should (equal "/tmp/a.el"
                 (yeah-turn--resource "edit" '("/tmp/a.el" "old" "new"))))
  (should (equal "/tmp/a.el" (yeah-turn--resource "delete" '("/tmp/a.el"))))
  ;; a call of a tool that touches something else is matched by that thing
  (should (equal "shell" (yeah-turn--resource "bash" '("git status"))))
  (should (equal "shell" (yeah-turn--resource "bash" '("ls -la"))))
  (should (equal "elisp" (yeah-turn--resource "eval" '("(+ 1 2)"))))
  (should (equal "process" (yeah-turn--resource "job-cancel" '("job-7"))))
  (should (equal "repository"
                 (yeah-turn--resource "git_commit"
                                    (list default-directory "message" nil))))
  ;; a tool that declares nothing keeps the oldest meaning
  (should (equal "*.el" (yeah-turn--resource "glob" '("*.el" "/tmp"))))
  (should (equal "nil" (yeah-turn--resource "run-status" nil))))

(ert-deftest yeah-turn-bash-outside-the-project-is-another-resource ()
  "A command that starts in another directory is not the shell of the project.
A grant of the project is about the shell of the project: a call that
names a directory outside the root names another resource, and the
grant does not answer it."
  (yeah-tools-names)
  (let ((root (make-temp-file "yeah-grant-root" t))
        (other (make-temp-file "yeah-grant-other" t))
        (home (make-temp-file "yeah-grant-home" t)))
    (unwind-protect
        (yeah-turn-grant-key--with-home root home
          (should (equal "shell" (yeah-turn--resource "bash" '("ls" nil nil))))
          (should (equal "shell" (yeah-turn--resource "bash" '("ls" nil "sub"))))
          (should (equal (concat "shell:" (file-name-as-directory other))
                         (yeah-turn--resource "bash" (list "ls" nil other))))
          (should (equal (concat "repository:" (file-name-as-directory other))
                         (yeah-turn--resource "git_commit"
                                              (list other "message" nil)))))
      (delete-directory root 'recursive)
      (delete-directory other 'recursive)
      (delete-directory home 'recursive))))

(provide 'test-yeah-turn-grant-key)
;;; test-yeah-turn-grant-key.el ends here
