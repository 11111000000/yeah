;;; test-yeah-acp-mode-prompt.el --- the model is told its mode -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:

;; The client of a session may change its mode mid-session; the change
;; is a fact of the journal, not of the conversation.  A model that
;; guesses its mode loses a turn to the guess -- the live session of
;; 2026-12-07 spent its "го билдмод" turn discovering what had already
;; happened.  The system prompt names the mode and what it means.

;;; Code:

(require 'ert)
(require 'yeah-acp)

(defun yeah-acp-mode-prompt-test--prompt (mode)
  "Return the system prompt of a session in MODE in a bare directory."
  (let ((temporary-directory (make-temp-file "yeah-mode-prompt" t)))
    (unwind-protect
        (yeah-acp--session-system-prompt
         (list :id "test" :cwd temporary-directory :mode mode))
      (delete-directory temporary-directory t))))

(ert-deftest yeah-acp-prompt-names-the-plan-mode ()
  "A session in the plan mode is told it looks and finishes with a
plan."
  (let ((prompt (yeah-acp-mode-prompt-test--prompt "plan")))
    (should (string-match-p "plan mode" prompt))
    (should (string-match-p "finish with a plan" prompt))))

(ert-deftest yeah-acp-prompt-names-the-build-mode ()
  "A session in the build mode is told it edits and verifies."
  (let ((prompt (yeah-acp-mode-prompt-test--prompt "build")))
    (should (string-match-p "build mode" prompt))))

(ert-deftest yeah-acp-prompt-names-the-default-mode ()
  "A session whose client named no mode is told the default."
  (let ((prompt (yeah-acp-mode-prompt-test--prompt nil)))
    (should (string-match-p "build mode" prompt))))

(provide 'test-yeah-acp-mode-prompt)
;;; test-yeah-acp-mode-prompt.el ends here
