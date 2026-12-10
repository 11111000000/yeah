;;; check-the-session-prompt-names-the-answer-and-its-language.el --- the prompt teaches the answer its channel and language -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The live session of 2026-12-10 (session-2-4ac805) was asked, in
;; Russian, what Yeah is; the model wrote its whole answer as thinking,
;; the client printed only the summary of the `finish' tool, and the
;; first summary was English.  The wire was honest -- the thought
;; chunks carried the full answer -- but nobody told the model where
;; the answer of the person lives.
;;
;; Since wave i68 the system prompt of a session names the two rules
;; the answer owes the person: the answer is the text of the message,
;; written in the language of the question, and the summary of
;; `finish' is a short report of the run, not the answer itself.
;;
;; Exit codes: 0 -- both rules are named; 1 -- one of them is not.

;;; Code:

(require 'cl-lib)
(require 'yeah-acp)

(let* ((root (make-temp-file "yeah-prompt-answer" t))
       (state (list :id "check-prompt"
                    :session nil
                    :cwd root
                    :mode "build"
                    :model "model-a"))
       (prompt (condition-case err
                   (yeah-acp--session-system-prompt state)
                 (error
                  (progn
                    (message "prompt-answer: the prompt of a session could not be built: %s"
                             (error-message-string err))
                    nil))))
       (failures nil))
  (unless (stringp prompt)
    (push "the system prompt of a session is not a string" failures))
  (when (stringp prompt)
    (unless (string-match-p "the text of your message" prompt)
      (push "the system prompt does not name the message as the answer"
            failures))
    (unless (string-match-p "language of their question" prompt)
      (push "the system prompt does not name the language of the answer"
            failures))
    (unless (and (string-match-p "road to the answer" prompt)
                 (string-match-p "the answer itself" prompt))
      (push "the system prompt does not say the thinking is the road"
            failures))
    (unless (and (string-match-p "short report of the" prompt)
                 (string-match-p "not the place for the answer" prompt))
      (push "the system prompt does not bound the summary of finish"
            failures)))
  (ignore-errors (delete-directory root t))
  (dolist (failure failures)
    (message "prompt-answer: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-session-prompt-names-the-answer-and-its-language.el ends here.
