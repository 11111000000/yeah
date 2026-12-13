;;; check-a-substantial-summary-finish-delivers-the-message.el --- the summary the person already reads becomes the answer -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The live session of 2026-12-13 (session-2-885f36) wrote summaries
;; of hundreds of characters beside its finish: the person read them
;; in the client, the journal swore the person had received no words,
;; and the ladder of refusals cost two rounds to teach the model what
;; it had already said.  Wave i110 delivers a substantial summary as
;; the message of the run -- one ask, no refusal, the journal tells
;; the truth.
;;
;; The verdict is decided by construction: the control renames the
;; call site of the promotion, and the check then fails by its own
;; assertion, because the run ends without the message again.
;;
;; Control (must answer exit 1):
;;   sed -i 's/(yeah-turn--maybe-promote-summary turn new)/nil/' lib/yeah-turn.el
;;
;; Exit codes: 0 -- a substantial summary is the delivery; 1 -- the
;; person leaves with a summary and no message.

;;; Code:

(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-turn)

(let* ((root (make-temp-file "yeah-summary-check" t))
       (session (yeah-session-open "summary-check" root))
       (summary (make-string 600 ?п))
       (failures nil)
       (turn nil))
  (unwind-protect
      (progn
        (setq turn (yeah-turn-run
                    session
                    "answer the person"
                    (lambda (_prompt callback)
                      (funcall callback
                               (list 'tool-call
                                     (list (list :name "finish")
                                           (list summary)
                                           nil))))
                    nil 60000 3))
        (let ((deadline (+ (float-time) 10)))
          (while (and (not (yeah-turn-done turn)) (< (float-time) deadline))
            (accept-process-output nil 0.05)))
        (unless (eq 'completed (yeah-turn-state turn))
          (push (format "the run ended in %S: a substantial summary is refused like an empty finish"
                        (yeah-turn-state turn))
                failures))
        (let ((records (yeah-session-records session))
              (message nil)
              (finish nil))
          (dolist (r records)
            (cond
             ((and (equal "assistant-message" (plist-get r :type))
                   (equal (plist-get r :payload) summary))
              (setq message r))
             ((equal "finish" (plist-get r :type))
              (setq finish r))))
          (unless message
            (push "the summary never reached the message channel" failures))
          (when (and message (not (eq (plist-get message :from-summary) t)))
            (push "the delivered summary does not say it was promoted" failures))
          (when (and finish (not (eq (plist-get finish :from-summary) t)))
            (push "the finish record does not name the promotion" failures))))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "summary-check: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-substantial-summary-finish-delivers-the-message.el ends here
