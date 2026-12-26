;;; test-yeah-job-bare-id.el --- a job answers its bare number -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:

;; The answers of the tools name ids like job-15, and a reader that
;; calls with the bare number is not wrong about the job: job-read and
;; job-status answer it.  The run of 2026-12-26 14:44 called job-read
;; with «15» four times and four times read «the job is gone» about a
;; job that was there; the refusal for a missing id still refuses.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-process)

(defmacro yeah-job-bare-id-test--with-registry (&rest body)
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

(ert-deftest yeah-job-bare-id-answers-the-bare-number ()
  "job-read and job-status answer the bare number the tool answers
printed, and both name the same job the full id names."
  (yeah-job-bare-id-test--with-registry
    (let* ((calls 0)
           (result 'pending)
           (id (yeah-process-bash (list "echo hi" 30 default-directory nil)
                                  (lambda (r) (cl-incf calls) (setq result r)))))
      (let ((deadline (+ (float-time) 30)))
        (while (and (eq result 'pending) (< (float-time) deadline))
          (accept-process-output nil 0.05)))
      (should (string-prefix-p "job-" id))
      (let ((bare (string-remove-prefix "job-" id)))
        (should (eq (yeah-process--lookup bare "job-read")
                    (yeah-process--lookup id "job-read")))
        (should (yeah-process-job-status bare))))))

(ert-deftest yeah-job-bare-id-refuses-a-missing-id ()
  "A bare number that names no job is refused, not guessed."
  (yeah-job-bare-id-test--with-registry
    (should-error (yeah-process--lookup "999" "job-read")
                  :type 'user-error)))

(provide 'test-yeah-job-bare-id)
;;; test-yeah-job-bare-id.el ends here
