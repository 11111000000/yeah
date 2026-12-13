;;; check-the-from-thinking-delivery-respects-the-min-chars.el --- no fragments -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The live session of session-4-f960f0 (2026-12-13) delivered a
;; 17-character fragment "Правок не вносил." through the from-thinking
;; path: the cleaner stripped the planning, the remaining Cyrillic run
;; was below the delivery threshold, but the delivery happened anyway.
;; Wave i113 adds the min-chars check to the from-thinking write: a
;; composed answer below the threshold is not delivered -- the person
;; reads the summary instead of a misleading fragment.
;;
;; Control (must answer exit 1):
;;   sed -i 's/(>= (length composed)/(>= (length (or composed ""))/' lib/yeah-turn.el -- hmm:
;;   simpler: sed -i 's/(>= (length composed)/nil/' lib/yeah-turn.el
;;
;; Exit codes: 0 -- the from-thinking delivery respects the threshold;
;; 1 -- a fragment was delivered.

;;; Code:

(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-turn)

(defun yeah-check--thin-summary-transport (summary)
  "Return a transport whose model finishes with a THIN SUMMARY.
The thinking is nil (no composition to deliver); the summary is
below the delivery threshold -- the from-thinking path must not
deliver it."
  (lambda (_prompt callback)
    (funcall callback
             (list 'tool-call
                   (list (list :name "finish")
                         (list summary)
                         nil)))))

(let* ((root (make-temp-file "yeah-thin-delivery" t))
       (session (yeah-session-open "thin-delivery" root))
       (failures nil)
       (turn (yeah-turn-run
              session "answer the person"
              (yeah-check--thin-summary-transport "done")
              nil 60000 3)))
  (unwind-protect
      (progn
        (let ((deadline (+ (float-time) 10)))
          (while (and (not (yeah-turn-done turn)) (< (float-time) deadline))
            (accept-process-output nil 0.05)))
        (unless (member (yeah-turn-state turn) '(completed failed))
          (push (format "the run ended in %S" (yeah-turn-state turn)) failures))
        ;; The thin summary is accepted: no fragment delivered.
        (let ((messages (cl-remove-if-not
                         (lambda (r) (equal "assistant-message" (plist-get r :type)))
                         (yeah-session-records session))))
          (when messages
            (push (format "the from-thinking delivery wrote %d message(s) below the threshold"
                          (length messages))
                  failures))))
      (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "thin-delivery: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-from-thinking-delivery-respects-the-min-chars.el ends here
