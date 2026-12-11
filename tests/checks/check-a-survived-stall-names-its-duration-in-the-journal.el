;;; check-a-survived-stall-names-its-duration-in-the-journal.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The freeze report of 2026-12-11 carried minutes of silence and no
;; number: a stall the kernel survived had no record, and the next
;; report could only say «froze for minutes».  The open item of
;; `docs/PLAN.md' §17.1 asked for the `main-thread-stall' record: a
;; stall the kernel survived should name its duration in the journal
;; at the moment of recovery.

;; The heartbeat is the refresh timer that already exists: it fires
;; every half second, it cannot fire while the main thread is frozen,
;; and the fire that follows the thaw measures the gap.  This check
;; runs the real thing in a real session buffer.

;; Three things are checked here.
;;
;; 1. Beats without a stall write no record.
;; 2. A real main-thread block -- a busy computation, no waiting, no
;;    redisplay -- is named by the fire that follows it, with its
;;    duration in milliseconds.
;; 3. The duration is a number in the honest range: at least the
;;    stall, at most the stall plus the patience of the check.

;; Exit codes: 0 -- the survived stall is named; 1 -- it is not.

;;; Code:

(require 'cl-lib)
(require 'yeah-approval)
(require 'yeah-product)

(defun yeah-check--stalls-of (session)
  "Return the main-thread-stall records of SESSION."
  (cl-remove-if-not
   (lambda (record)
     (equal "main-thread-stall" (plist-get record :type)))
   (yeah-session-records session)))

(let* ((failures nil)
       (project (make-temp-file "yeah-stall-check" t))
       (yeah-data-home (make-temp-file "yeah-stall-data" t))
       (yeah-product-refresh-interval 0.05)
       (yeah-product-stall-threshold 0.5)
       (buffer nil))
  (unwind-protect
      (progn
        (setq buffer
              (yeah-product-open
               project
               (lambda (_prompt callback)
                 (funcall callback "the answer"))
               #'yeah-approval-policy-decision))
        (with-current-buffer buffer
          (let ((session (yeah-control-session yeah-product--control)))
            ;; 1. Beats without a stall write no record.
            (sit-for 0.2)
            (when (yeah-check--stalls-of session)
              (push "beats without a stall wrote a stall record"
                    failures))
            ;; 2. A real main-thread block: no waiting, no redisplay.
            (let ((deadline (+ (float-time) 1.0)))
              (while (< (float-time) deadline)
                (ignore)))
            ;; The fire that follows the thaw names the stall.
            (sit-for 0.3)
            (let ((stalls (yeah-check--stalls-of session)))
              (unless (= 1 (length stalls))
                (push (format "the stall left %d records, not one"
                              (length stalls))
                      failures))
              (dolist (stall stalls)
                (let ((duration (plist-get stall :duration_ms)))
                  (unless (and (numberp duration)
                               (>= duration 500)
                               (<= duration 2500))
                    (push (format "the stall duration is %s, not the honest range"
                                  duration)
                          failures))))))))
    (when (buffer-live-p buffer)
      (kill-buffer buffer))
    (ignore-errors (delete-directory project t))
    (ignore-errors (delete-directory yeah-data-home t)))
  (dolist (failure failures)
    (message "stall-heartbeat: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-survived-stall-names-its-duration-in-the-journal.el ends here
