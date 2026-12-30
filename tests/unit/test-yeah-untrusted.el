;;; test-yeah-untrusted.el --- ERT tests for opening an untrusted file -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;; Emacs runs the local variables of a file and the directory-local variables of
;; its directory when it opens it.  That code belongs to the project, and the
;; project is untrusted input: the harness opens the files of the project on
;; behalf of the model, and it must not run the code of the project in the
;; Emacs of the person.  The test puts a file with such variables into a
;; temporary directory and edits it with the configuration of an Emacs that
;; obeys them, which is the configuration that would run the code.
;;
;; The file asks for a mode and for an eval.  The mode is the sharp edge: Emacs
;; calls the function that the mode names, and the name may be a function of
;; the project.  The eval runs when the mode runs its hooks, which is what a
;; major mode does.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-edit)
(require 'yeah-files)
(require 'yeah-tools)

(defvar yeah-untrusted-test--mode-ran nil
  "Non-nil when the mode named by the local variables of the file was called.")

(defvar yeah-untrusted-test--eval-ran nil
  "Non-nil when the eval entry of the local variables of the file ran.")

(defun yeah-untrusted-test--evil-mode ()
  "The mode that the local variables of the file ask for.
It records that it was called and runs its hooks, the way a major mode does,
so that the local variables of the file are applied under it."
  (setq yeah-untrusted-test--mode-ran t)
  (run-mode-hooks 'yeah-untrusted-test--evil-mode-hook))

(defun yeah-untrusted-test--file (directory)
  "Write a file with local variables into DIRECTORY and return its path.
The file asks for a mode that records that it was called and for an eval
entry that records that it ran."
  (let ((path (expand-file-name "guarded.txt" directory)))
    (with-temp-file path
      (insert "alpha beta\n")
      ;; The name of the section is split, so that this file does not
      ;; hold a block of local variables of its own.
      (insert (concat ";; Local Var" "iables:\n"))
      (insert ";; mode: yeah-untrusted-test--evil\n")
      (insert ";; eval: (setq yeah-untrusted-test--eval-ran t)\n")
      (insert ";; End:\n"))
    path))

(defun yeah-untrusted-test--cleanup (path)
  "Delete PATH and kill its visiting buffer without saving."
  (let ((buffer (find-buffer-visiting path)))
    (when (buffer-live-p buffer)
      (with-current-buffer buffer
        (set-buffer-modified-p nil))
      (kill-buffer buffer)))
  (when (file-exists-p path)
    (delete-file path)))

(ert-deftest yeah-untrusted-an-edit-does-not-run-the-local-variables ()
  "An edit of a file whose local variables would run Elisp does not run it,
even when the Emacs of the person obeys those variables."
  (yeah-tools-reset-for-test)
  (unwind-protect
      (progn
        (yeah-tools-unregister "edit")
        (yeah-tools-unregister "write")
        (dolist (spec (yeah-edit-tools))
          (yeah-tools-register spec))
        (let* ((directory (file-name-as-directory (make-temp-file "yeah-untrusted-" t)))
               (path (yeah-untrusted-test--file directory)))
          (unwind-protect
              (progn
                (setq yeah-untrusted-test--mode-ran nil)
                (setq yeah-untrusted-test--eval-ran nil)
                ;; The configuration of an Emacs that obeys the local
                ;; variables of the files it opens.
                (let ((enable-local-variables t)
                      (enable-local-eval t)
                      (enable-dir-local-variables t))
                  (let ((result (yeah-tools-call
                                 "edit" (list path "beta" "omega"))))
                    (should (yeah-result-success-p result))
                    (should-not yeah-untrusted-test--mode-ran)
                    (should-not yeah-untrusted-test--eval-ran))))
            (yeah-untrusted-test--cleanup path)
            (delete-directory directory t))))
    (yeah-tools-reset-for-test)))

(defvar yeah-untrusted-test--handler-fired nil
  "Non-nil when the foreign stub handler ran on an operation.")

(defun yeah-untrusted-test--stub-handler (operation &rest args)
  "A foreign handler in the style of openwith: it fires on a read.
An operation it does not handle is declined the way a real handler
declines: the operation runs again with this handler inhibited."
  (if (eq operation 'insert-file-contents)
      (progn
        (setq yeah-untrusted-test--handler-fired t)
        (error "Opened file in external program"))
    (let ((inhibit-file-name-operation operation)
          (inhibit-file-name-handlers
           (list #'yeah-untrusted-test--stub-handler)))
      (apply operation args))))

(defun yeah-untrusted-test--plant-handler (path)
  "Put the stub handler into `file-name-handler-alist' for PATH.
Return the old alist: the caller restores it."
  (setq yeah-untrusted-test--handler-fired nil)
  (let ((old file-name-handler-alist))
    (setq file-name-handler-alist
          (cons (cons (concat (regexp-quote path) "\\'")
                      #'yeah-untrusted-test--stub-handler)
                file-name-handler-alist))
    old))

(defun yeah-untrusted-test--read-clean (directory)
  "Write a plain text file into DIRECTORY and return its path."
  (let ((path (expand-file-name "plain.txt" directory)))
    (with-temp-file path (insert "plain text\n"))
    path))

(defun yeah-untrusted-test--cleanup (path)
  "Kill the buffer of PATH and remove it."
  (let ((buffer (get-file-buffer path)))
    (when (buffer-live-p buffer) (kill-buffer buffer)))
  (delete-file path))

(defun yeah-untrusted-test--stub-case (read-form)
  "Run READ-FORM against a file guarded by the stub handler.
The alist is restored; the flag says whether the handler fired."
  (let* ((directory (file-name-as-directory
                     (make-temp-file "yeah-untrusted-shield-" t)))
         (path (yeah-untrusted-test--read-clean directory)))
    (unwind-protect
        (let ((old (yeah-untrusted-test--plant-handler path)))
          (unwind-protect
              (funcall read-form path)
            (setq file-name-handler-alist old)
            (yeah-untrusted-test--cleanup path)
            (delete-directory directory t))))))

(ert-deftest yeah-untrusted-a-read-ignores-foreign-file-handlers ()
  "A read through the tool path runs no foreign file name handler.
The same stub fires without the shield: the control bites."
  (yeah-tools-reset-for-test)
  (unwind-protect
      (progn
        (yeah-tools-unregister "read")
        (yeah-tools-register (car (yeah-files-tools)))
        ;; The kernel read: the handler must not fire.
        (let ((outcome (yeah-untrusted-test--stub-case
                        (lambda (path)
                          (let ((result (yeah-tools-call
                                         "read" (list path))))
                            (should (yeah-result-success-p result))
                            (should-not yeah-untrusted-test--handler-fired)
                            (should (string-match-p
                                     "plain text"
                                     (plist-get result :content))))))))
          (should outcome))
        ;; The control: without the shield the stub fires.
        (let ((outcome (yeah-untrusted-test--stub-case
                        (lambda (path)
                          (should-error
                           (with-temp-buffer
                             (insert-file-contents path))
                           :type 'error)
                          t))))
          (should outcome)
          (should yeah-untrusted-test--handler-fired)))
    (yeah-tools-reset-for-test)))

(provide 'test-yeah-untrusted)
;;; test-yeah-untrusted.el ends here
