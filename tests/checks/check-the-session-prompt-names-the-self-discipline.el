;;; check-the-session-prompt-names-the-self-discipline.el --- the prompt knows the runtime -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The live session of 2026-12-13 (session-2-885f36) paid for the
;; rules of its own runtime with lost answers: the answer left in the
;; thinking twice, a batch slid past the delivery guard, a budget
;; nudge taught the wrong channel.  This check holds the block of
;; self-knowledge in the system prompt of every session: the model
;; hears the rules before its first word, the number of the stray
;; threshold is the number the kernel actually keeps, and the block
;; stands before the conventions of the project -- the conventions are
;; cut at the limit of the harness, and the block must survive the
;; cut.
;;
;; Control (must answer exit 1):
;;   sed -i 's/(yeah-acp--self-discipline-text)/(yeah-acp--removed-discipline-text)/' lib/yeah-acp.el
;;
;; Exit codes: 0 -- the prompt knows the runtime; 1 -- the model is
;; sent blind.

;;; Code:

(require 'cl-lib)
(require 'yeah-acp)

(let* ((root (make-temp-file "yeah-self-discipline" t))
       ;; The conventions of the project exist in every real workspace:
       ;; a minimal AGENTS.md makes the order of the prompt provable.
       (_ (with-temp-file (expand-file-name "AGENTS.md" root)
            (insert "The conventions of the project of this check.\n")))
       (state (list :id "check-self-discipline"
                    :session nil
                    :cwd root
                    :mode "build"
                    :model "model-a"))
       (prompt (condition-case err
                   (yeah-acp--session-system-prompt state)
                 (error
                  (progn
                    (message "self-discipline: the prompt could not be built: %s"
                             (error-message-string err))
                    nil))))
       (failures nil))
  (unwind-protect
      (progn
        (unless (stringp prompt)
          (push "the system prompt of a session is not a string" failures))
        (when (stringp prompt)
          (unless (string-match-p "You run inside the Yeah harness" prompt)
            (push "the system prompt does not carry the self-discipline block"
                  failures))
          (unless (string-match-p
                   (number-to-string yeah-turn-delivery-min-text-chars)
                   prompt)
            (push "the block does not name the live stray threshold of the turn"
                  failures))
          (unless (string-match-p
                   "When the person reports that thinking leaked" prompt)
            (push "the block does not teach the response to a reported leak"
                  failures))
          (unless (string-match-p
                   "corrected answer as message text immediately" prompt)
            (push "the block does not name the message channel after a leak"
                  failures))
          (let ((block (string-match-p "You run inside the Yeah harness"
                                       prompt))
                (conventions (string-match-p "The conventions of the project"
                                             prompt)))
            (unless (and block conventions (< block conventions))
              (push "the block does not stand before the conventions of the project"
                    failures)))))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "self-discipline: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-session-prompt-names-the-self-discipline.el ends here
