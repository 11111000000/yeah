;;; check-the-session-prompt-names-the-answer-and-its-language.el --- the prompt teaches the answer its channel and the language of the person -*- lexical-binding: t; no-byte-compile: t -*-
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
;; and the summary of `finish' is a short report of the run, not the
;; answer itself.  The language of the answer was the language of the
;; question until the owner's decision of 2026-12-29 (wave i299): the
;; setting of the person governs it now -- English by default, Russian
;; when the setting says so, regardless of the language of the
;; question.  The lesson of 2026-12-10 stands: the answer lives in the
;; message, and the prompt names the language the person reads.
;;
;; Control (must answer exit 1):
;;   sed -i 's/(assq (yeah-i18n-language) yeah-i18n--language-names)/(assq (quote en) yeah-i18n--language-names)/' lib/yeah-i18n.el
;;
;; Exit codes: 0 -- the channel and the configured language are named
;; on the default and on the Russian setting; 1 -- one of them is not.

;;; Code:

(require 'cl-lib)
(require 'yeah-acp)
(require 'yeah-say)
(require 'yeah-turn)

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
    (unless (string-match-p "written in English" prompt)
      (push "the default system prompt does not name English as the answer language"
            failures))
    (unless (string-match-p "regardless of the language of the question" prompt)
      (push "the system prompt does not say the setting governs over the question"
            failures))
    (let ((yeah-language 'ru))
      (unless (string-match-p "written in Russian"
                              (yeah-acp--session-system-prompt state))
        (push "the system prompt does not follow the Russian setting"
              failures))
      (unless (string-match-p "in Russian"
                              (plist-get (car (yeah-say-tools)) :description))
        (push "the say description does not follow the Russian setting"
              failures))
      (unless (and (string-match-p "in Russian"
                                   (yeah-turn-delivery-synthesis-refusal))
                   (string-match-p "in Russian"
                                   (yeah-turn-delivery-refusal-with-thinking)))
        (push "the delivery refusals do not follow the Russian setting"
              failures)))
    (unless (string-match-p "in English"
                            (plist-get (car (yeah-say-tools)) :description))
      (push "the say description does not name the default language" failures))
    (unless (and (string-match-p "in English"
                                 (yeah-turn-delivery-synthesis-refusal))
                 (string-match-p "in English"
                                 (yeah-turn-delivery-refusal-with-thinking)))
      (push "the delivery refusals do not name the default language" failures))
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

;;; check-the-session-prompt-names-the-answer-and-its-language.el ends here
