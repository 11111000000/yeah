;;; check-a-hidden-frame-names-no-stall.el --- suspension is no stall -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The phone wrote hours of `main-thread-stall' on every return to the
;; app (the walk of 2026-12-21): the heartbeat measures the gap between
;; two fires of the refresh timer, and on Android the gap across a
;; backgrounded app is the OS suspending the process -- the OS hides
;; the frame (`onStop' iconifies it, the port delivers ICONIFY) before
;; it freezes the process, and the fire that follows the thaw named the
;; whole background time a stall of a thread nobody was looking at.

;; The witness stays honest the same way: the beat that sees an
;; iconified frame says nothing and forgets the baseline; the first
;; beat after the return clears the suspension and restarts the
;; baseline without a record; a real block of a visible frame is named
;; again, from the new baseline only.  This check runs the real thing
;; in a real session buffer, with the visibility of the frame stubbed
;; -- the C-level iconify cannot run in a batch check, the bookkeeping
;; that reads it can.

;; Exit codes: 0 -- a hidden frame names no stall and a visible frame
;; still names one; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-approval)
(require 'yeah-product)

(defvar yeah-check--failures nil
  "The failures this check found.")

(defun yeah-check--stalls-of (session)
  "Return the main-thread-stall records of SESSION."
  (cl-remove-if-not
   (lambda (record)
     (equal "main-thread-stall" (plist-get record :type)))
   (yeah-session-records session)))

(defun yeah-check--busy (seconds)
  "Hold the main thread busy for SECONDS: no waiting, no redisplay."
  (let ((deadline (+ (float-time) seconds)))
    (while (< (float-time) deadline)
      (ignore))))

(defun yeah-check--note (ok what)
  "Record a failure named WHAT unless OK holds."
  (unless ok
    (push what yeah-check--failures)))

(defun yeah-check--note-range (records what)
  "Note a failure for every record of RECORDS out of the honest range."
  (dolist (record records)
    (let ((duration (plist-get record :duration_ms)))
      (unless (and (numberp duration)
                   (>= duration 500)
                   (<= duration 2500))
        (push (format "%s: the duration is %s" what duration)
              yeah-check--failures)))))

(let* ((project (make-temp-file "yeah-hidden-stall" t))
       (yeah-data-home (make-temp-file "yeah-hidden-data" t))
       (yeah-product-refresh-interval 0.05)
       (yeah-product-stall-threshold 0.5)
       (buffer nil)
       (session nil))
  (unwind-protect
      (progn
        (setq buffer
              (yeah-product-open
               project
               (lambda (_prompt callback)
                 (funcall callback "the answer"))
               #'yeah-approval-policy-decision))
        (setq session
              (with-current-buffer buffer
                (yeah-control-session yeah-product--control)))
        ;; The frame went away: the beats forget the baseline, and the
        ;; silence of the background writes no record.
        (cl-letf (((symbol-function 'frame-visible-p)
                   (lambda (_frame) 'icon)))
          (sit-for 0.2)
          (yeah-check--busy 1.0)
          (sit-for 0.2)
          (yeah-check--note (= 0 (length (yeah-check--stalls-of session)))
                            "a silence across a hidden frame wrote a stall"))
        ;; The return: the suspension clears without a record -- the
        ;; old code named this whole silence a stall.
        (yeah-check--busy 1.0)
        (sit-for 0.2)
        (yeah-check--note (= 0 (length (yeah-check--stalls-of session)))
                          "the return named the background silence a stall")
        ;; A real block of the visible frame is named again, and only
        ;; once, from the baseline the return set.
        (yeah-check--busy 1.0)
        (sit-for 0.3)
        (let ((stalls (yeah-check--stalls-of session)))
          (yeah-check--note (= 1 (length stalls))
                            (format "the visible block left %d records, not one"
                                    (length stalls)))
          (yeah-check--note-range stalls "the visible block")))
    (when (buffer-live-p buffer)
      (kill-buffer buffer))
    (ignore-errors (delete-directory project t))
    (ignore-errors (delete-directory yeah-data-home t))))
(dolist (failure yeah-check--failures)
  (message "hidden-frame-stall: %s" failure))
(if yeah-check--failures
    (kill-emacs 1)
  (kill-emacs 0))

;;; check-a-hidden-frame-names-no-stall.el ends here
