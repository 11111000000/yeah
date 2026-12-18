;;; check-a-job-is-waited-for-not-watched.el --- the polls are refused -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free for use under the Apache License, Version 2.0.

;;; Commentary:
;;
;; The live session of 2026-12-18 (session-3-b37be2) read one job
;; forty-three times in a row -- each read a roundtrip the wait would
;; have delivered, and the run's budget paid for every one.  A job is
;; waited for, not watched: after `yeah-process-job-read-streak-limit'
;; reads of a still-running job without a wait between them, the read
;; is refused with the road named -- `job-wait' -- and the wait starts
;; the streak over.
;;
;; The job here is a real process of the check itself: a shell that
;; runs for a moment and is cancelled by the registry teardown.

;;; Code:

(require 'cl-lib)
(require 'yeah-process)

(defun yeah-check--process-handler (name)
  "Return the handler for the process tool named NAME."
  (plist-get
   (cl-find-if (lambda (spec) (equal name (plist-get spec :name)))
               (yeah-process-tools))
   :handler))

(defmacro yeah-check--with-jobs (&rest body)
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

(defun yeah-check--read-signals-job-wait-p (id)
  "Read ID once and return non-nil when the read is refused for polling."
  (condition-case err
      (progn (yeah-process-job-read id) nil)
    (user-error
     (let ((message (format "%s" (cdr err))))
       (and (string-match-p "job-wait" message)
            (string-match-p "waited for, not watched" message))))))

(condition-case nil
    (yeah-check--with-jobs
     (let (result)
       ;; A job that runs for a moment: the reads happen while it lives.
       (let ((id (funcall (yeah-check--process-handler "bash")
                          '("sleep 2 && echo done" 2)
                          (lambda (value) (setq result value)))))
         ;; Four reads pass: the streak is under the limit.
         (dotimes (_ 4)
           (yeah-process-job-read id))
         ;; The fourth read of a still-running job is refused with the
         ;; road named -- the polls are not the wait.
         (unless (yeah-check--read-signals-job-wait-p id)
           (kill-emacs 1))
         ;; A wait starts the streak over: the reads after it are new.
         (setf (yeah-process--job-read-streak
                (gethash id yeah-process--jobs))
               0)
         (yeah-process-job-read id)
         ;; The job settles: the reads of a settled job are free.
         (yeah-process--settle (gethash id yeah-process--jobs)
                               "completed" 0 nil nil)
         (yeah-process-job-read id)
         (message "job-wait-guard: a job is waited for, not watched")
         (kill-emacs 0))))
  (error
   (message "job-wait-guard: the scenario itself failed: %S" err)
   (kill-emacs 1)))

;;; check-a-job-is-waited-for-not-watched.el ends here
