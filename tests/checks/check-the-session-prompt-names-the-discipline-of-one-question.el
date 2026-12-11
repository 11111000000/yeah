;;; check-the-session-prompt-names-the-discipline-of-one-question.el --- the prompt teaches one question per call -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The live run of 2026-12-11 (session-2-18cb68, turn 2) asked
;; fifty-three requests for a release that five had answered: `git
;; log v0.11.0..HEAD' five times, the format of the tag four times,
;; eight reads of one line range of the site.  The person interrupted
;; the run before it created the tag.
;;
;; Since wave i79 the system prompt of a session names the discipline
;; of the question: one question, one call; the answer already in the
;; context is read, not re-asked; independent calls travel in one
;; block.
;;
;; Exit codes: 0 -- the discipline is named; 1 -- it is not.

;;; Code:

(require 'cl-lib)
(require 'yeah-acp)

(let* ((root (make-temp-file "yeah-prompt-question" t))
       (state (list :id "check-prompt"
                    :session nil
                    :cwd root
                    :mode "build"
                    :model "model-a"))
       (prompt (condition-case err
                   (yeah-acp--session-system-prompt state)
                 (error
                  (progn
                    (message "prompt-question: the prompt of a session could not be built: %s"
                             (error-message-string err))
                    nil))))
       (failures nil))
  (unless (stringp prompt)
    (push "the system prompt of a session is not a string" failures))
  (when (stringp prompt)
    (unless (string-match-p "One question, one call" prompt)
      (push "the system prompt does not open the discipline with its rule"
            failures))
    (unless (string-match-p "read its result again instead of asking" prompt)
      (push "the system prompt does not say to read the answer already held"
            failures))
    (unless (string-match-p "one block" prompt)
      (push "the system prompt does not say to batch independent calls"
            failures))
    (unless (string-match-p "a repeat of the question is a repeat of the cost" prompt)
      (push "the system prompt does not name the cost of the repeat"
            failures)))
  (ignore-errors (delete-directory root t))
  (dolist (failure failures)
    (message "prompt-question: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-session-prompt-names-the-discipline-of-one-question.el ends here.
