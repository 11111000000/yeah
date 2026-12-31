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
;; The finish arrives in both shapes the wire sends -- the positional
;; list the registry declares and the plist gptel delivers -- through
;; one helper, the two rows a line apart: the promotion must act on
;; either (wave i317).
;;
;; Exit codes: 0 -- a substantial summary is the delivery; 1 -- the
;; person leaves with a summary and no message.

;;; Code:

(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-turn)

(defun yeah-check--finish-args (summary form)
  "Return the arguments of a finish call carrying SUMMARY.
FORM \\='plist builds `(:summary SUMMARY)', the shape gptel hands
the kernel; FORM \\='positional builds `(list SUMMARY)', the shape
the registry declares."
  (if (eq form 'plist)
      (list :summary summary)
    (list summary)))

(defun yeah-check--run-scenario (root summary form failures)
  "Run a summary delivery into a session under ROOT, in FORM.
Push a failure onto FAILURES for every way the summary fails to
become the message of the run, and return the list -- the caller
collects the return, a push on a parameter never reaches it."
  (let* ((session (yeah-session-open "summary-check" root))
         (turn (yeah-turn-run
                session
                "answer the person"
                (lambda (_prompt callback)
                  (funcall callback
                           (list 'tool-call
                                 (list (list :name "finish")
                                       (yeah-check--finish-args summary form)
                                       nil))))
                nil 60000 3)))
    (let ((deadline (+ (float-time) 10)))
      (while (and (not (yeah-turn-done turn)) (< (float-time) deadline))
        (accept-process-output nil 0.05)))
    (unless (eq 'completed (yeah-turn-state turn))
      (push (format "%S: the run ended in %S: a substantial summary is refused like an empty finish"
                    form (yeah-turn-state turn))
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
        (push (format "%S: the summary never reached the message channel" form)
              failures))
      (when (and message (not (eq (plist-get message :from-summary) t)))
        (push (format "%S: the delivered summary does not say it was promoted" form)
              failures))
      (when (and finish (not (eq (plist-get finish :from-summary) t)))
        (push (format "%S: the finish record does not name the promotion" form)
              failures)))
    failures))

(let* ((summary (make-string 600 ?п))
       (failures nil)
       (root nil))
  (unwind-protect
      (progn
        (dolist (form '(positional plist))
          (setq root (make-temp-file "yeah-summary-check" t))
          (setq failures (yeah-check--run-scenario root summary form failures))
          (delete-directory root t)
          (setq root nil)))
    (when root (ignore-errors (delete-directory root t))))
  (dolist (failure failures)
    (message "summary-check: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-substantial-summary-finish-delivers-the-message.el ends here
