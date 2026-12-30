;;; test-yeah-eval-child.el --- tests for the child evaluation -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:

;; The child Emacs is the standing road of the evaluation: a crash of
;; the code is a crash of the child, a hang is bounded by the timeout,
;; and the agent keeps living.  The child runs with the account of the
;; person -- not a security sandbox.
;;
;; The child is a job: the handler returns the handle at once and the
;; continuation is called once by the settlement.  The first version
;; spun the event loop for up to two minutes, sent the code as the
;; argument of `--eval' -- which evaluates one form -- and printed no
;; value at all: three forms, the first evaluated, the answer `exit: 0'.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-eval-child)

(defmacro yeah-eval-child-test--with-registry (&rest body)
  "Run BODY with an isolated job registry and clean up its live processes."
  (declare (indent 0))
  `(let ((yeah-process--jobs (make-hash-table :test 'equal))
         (yeah-process--next-id 0))
     (unwind-protect
         (progn ,@body)
       (maphash
        (lambda (_id job)
          (unless (yeah-process--job-settled job)
            (yeah-process--settle job "cancelled" nil nil t)))
        yeah-process--jobs))))

(defun yeah-eval-child-test--settle (code)
  "Evaluate CODE in a child and wait for its job.
Return the id of the job, the number of times the continuation was
called, and the last result it was called with."
  (let ((calls 0)
        (result 'pending)
        (id nil))
    (setq id (yeah-eval-child (list code)
                              (lambda (r) (cl-incf calls) (setq result r))))
    (let ((deadline (+ (float-time) 30)))
      (while (and (eq result 'pending) (< (float-time) deadline))
        (accept-process-output nil 0.05)))
    (list id calls result)))

(ert-deftest yeah-eval-child-every-form-runs-and-the-last-value-is-printed ()
  "The forms evaluate in order and the output carries the value of the
last one.  `--eval' evaluates one form of its argument: the first
version evaluated the first form only and answered `exit: 0'."
  (yeah-eval-child-test--with-registry
    (pcase-let ((`(,id ,calls ,result)
                 (yeah-eval-child-test--settle
                  "(setq acc 1) (setq acc (+ acc 41)) acc")))
      (should (stringp id))
      ;; the continuation is called once, by the settlement
      (should (= 1 calls))
      (should (equal "42\n" (plist-get result :content)))
      (should (eq t (plist-get result :ok)))
      (should (equal 0 (plist-get (plist-get result :metadata) :exit))))))

(ert-deftest yeah-eval-child-an-error-is-the-exit-of-the-child ()
  "An error of the code is the exit of the child with the code 1, and
its name is on the output.  The first version never reached the second
form and answered `exit: 0'."
  (yeah-eval-child-test--with-registry
    (pcase-let ((`(,_id _calls ,result)
                 (yeah-eval-child-test--settle "(+ 1 1) (car 'nope)")))
      (should (equal 1 (plist-get (plist-get result :metadata) :exit)))
      (should (string-match-p "yeah-eval-child:" (plist-get result :content)))
      (should (string-match-p "listp" (plist-get result :content)))))
  ;; code that does not read is refused by the child as well
  (yeah-eval-child-test--with-registry
    (pcase-let ((`(_ _ ,result)
                 (yeah-eval-child-test--settle "(car")))
      (should (equal 1 (plist-get (plist-get result :metadata) :exit)))
      (should (string-match-p "does not read" (plist-get result :content))))))

(ert-deftest yeah-eval-child-a-hang-is-bounded-by-the-timeout ()
  "A child that hangs is stopped at the timeout: the job settles as a
timeout, its answer names it, and the child is gone.  Unknown is never
pass."
  (yeah-eval-child-test--with-registry
    (let ((yeah-eval-child-timeout 1))
      (pcase-let ((`(,id ,calls ,result)
                   (yeah-eval-child-test--settle "(while t (sit-for 1))")))
        (should (= 1 calls))
        (should (equal "timeout"
                       (plist-get (plist-get result :metadata) :status)))
        (should (eq t (plist-get (plist-get result :metadata) :timeout)))
        (should (string-match-p "stopped after 1 seconds"
                                (plist-get result :note)))
        (should-not (process-live-p
                     (yeah-process--job-process
                      (gethash id yeah-process--jobs))))))))

(ert-deftest yeah-eval-child-the-call-returns-at-once ()
  "The handler returns the handle of the job before the child answers,
and the editor never spins under its own tool: the first version
waited for the child by spinning the event loop."
  (yeah-eval-child-test--with-registry
    (let ((calls 0))
      (let ((id (yeah-eval-child (list "(sleep 0.5) 7")
                                 (lambda (_r) (cl-incf calls)))))
        (should (stringp id))
        ;; nothing has settled yet: the child is still asleep
        (should (= 0 calls))
        (yeah-process-job-cancel id))
      ;; a cancelled job answers its continuation once
      (let ((deadline (+ (float-time) 5)))
        (while (and (= calls 0) (< (float-time) deadline))
          (accept-process-output nil 0.02)))
      (should (= 1 calls)))))

(ert-deftest yeah-eval-child-the-answer-names-the-tool-of-the-job ()
  "The answer is the answer of a job, and its note names the tool: a
job of a child Emacs does not read as a job of the shell."
  (yeah-eval-child-test--with-registry
    (pcase-let ((`(,id _calls ,result)
                 (yeah-eval-child-test--settle "(length \"λю\")")))
      ;; the code arrives as the code whatever the locale of the
      ;; child is
      (should (equal "2\n" (plist-get result :content)))
      (should (string-prefix-p (format "eval-child %s: " id)
                               (plist-get result :note)))
      (should (equal "eval-child"
                     (plist-get (plist-get result :metadata) :tool))))))

(ert-deftest yeah-eval-child-a-code-too-long-is-refused-before-anything-starts ()
  "The code rides the command line of the child, and one argument has
a ceiling: a longer code is refused by name, and no child starts."
  (yeah-eval-child-test--with-registry
    (let ((err nil))
      (condition-case e
          (yeah-eval-child (list (make-string 130000 ?x)) #'ignore)
        (user-error (setq err e)))
      (should (string-match-p "too long for the command line"
                              (error-message-string err)))
      (should (= 0 (hash-table-count yeah-process--jobs))))
    ;; the input is checked before it reaches the child
    (let ((err nil))
      (condition-case e
          (yeah-eval-child (list 42) #'ignore)
        (user-error (setq err e)))
      (should (string-match-p "yeah-eval-child: CODE must be a string"
                              (error-message-string err))))))

(ert-deftest yeah-eval-child-a-platform-without-a-child-fails-by-name ()
  "Nothing to start is a failed tool that says so: never a false
success, and the continuation is not called."
  (yeah-eval-child-test--with-registry
    (let ((yeah-eval-child-emacs "/nonexistent/emacs")
          (calls 0)
          (err nil))
      (condition-case e
          (yeah-eval-child (list "(+ 1 2)") (lambda (_r) (cl-incf calls)))
        (error (setq err e)))
      (should err)
      (should (= 0 calls))
      (should (= 0 (hash-table-count yeah-process--jobs))))))

(ert-deftest yeah-eval-child-the-specification-is-the-job-of-a-child ()
  "The tool is asynchronous, its risk is execute, and its resource is
its own: a grant of the living evaluation does not open the child."
  (let ((spec (car (yeah-eval-child-tools))))
    (should (equal "eval-child" (plist-get spec :name)))
    (should (eq t (plist-get spec :async)))
    (should (equal "execute" (plist-get spec :risk)))
    (should (equal "elisp-child" (plist-get spec :resource)))
    (should (eq #'yeah-eval-child (plist-get spec :handler)))))

(provide 'test-yeah-eval-child)
;;; test-yeah-eval-child.el ends here

(defvar yeah-eval-child--probe-marker nil)
(ert-deftest yeah-eval-child-probe-cannot-mutate-the-parent ()
  "A probe that sets a global in the child leaves the parent untouched."
  (yeah-eval-child-test--with-registry
    (let ((yeah-eval-child--probe-marker 0))
      (let* ((settled (yeah-eval-child-test--settle
                       "(setq yeah-eval-child--probe-marker 42) yeah-eval-child--probe-marker"))
             (result (nth 2 settled)))
        (should (string-match-p "42" (plist-get result :content)))
        (should (equal 0 yeah-eval-child--probe-marker))))))
