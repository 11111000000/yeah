;;; check-a-record-push-refreshes-the-journal.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The complaint of 2026-12-30: a sent request should appear in the
;; journal at once, not after the next half-second poll.  The refresh
;; timer polls; this check pins the push.  The poll interval is set to
;; thirty seconds so it cannot fire inside the check, a user-message
;; record is appended, and the journal buffer must carry it after the
;; coalescing delay alone.  Without the push listener on
;; `yeah-events-write-functions' the record waits for the poll and the
;; buffer stays empty of it -- the negative control.

;; Exit codes: 0 -- the record reached the journal without the poll;
;; 1 -- it did not.

;;; Code:

(require 'cl-lib)
(require 'yeah-approval)
(require 'yeah-product)

(let* ((failures nil)
       (project (make-temp-file "yeah-push-" t))
       (yeah-data-home (make-temp-file "yeah-push-data-" t))
       (yeah-product-refresh-interval 30)
       (buffer nil))
  (unwind-protect
      (progn
        (setq buffer
              (yeah-product-open
               project
               (lambda (_prompt callback) (funcall callback "ok"))
               #'yeah-approval-policy-decision))
        (with-current-buffer buffer
          (let ((session (yeah-control-session yeah-product--control))
                (marker "PUSH-PROBE-7f3a9c"))
            (yeah-events-write session "user-message" :payload marker)
            ;; The push coalesces at `yeah-journal--update-delay' (0.05 s);
            ;; the poll is thirty seconds away and cannot deliver it.
            (sit-for 0.4)
            (unless (string-match-p marker (buffer-string))
              (push "the sent record did not reach the journal without the poll"
                    failures)))))
    (when (buffer-live-p buffer)
      (kill-buffer buffer))
    (ignore-errors (delete-directory project t))
    (ignore-errors (delete-directory yeah-data-home t)))
  (dolist (failure failures)
    (message "push-refresh: %s" failure))
  (kill-emacs (if failures 1 0)))

;;; check-a-record-push-refreshes-the-journal.el ends here
