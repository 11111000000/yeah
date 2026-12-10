;;; check-the-session-prompt-names-the-journal-discipline.el --- the prompt teaches the journal discipline -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The live session of 2026-12-10 (session-2-f0236e) said its journal
;; was cleaned -- one permission-auto record instead of the pairs --
;; while its own journal held eighty pairs of permission records: the
;; model quoted the claim of a wave and did not measure the session it
;; was answering.  The turn before it had even counted the pairs.
;;
;; The rule of wave i48 made the discipline a law of the reports of
;; the waves; this check makes it a habit of every session: the system
;; prompt of the session tells the model that a number about the
;; session it answers comes from journal of that session, through
;; `journal-query', and not from the claim of a document.
;;
;; Exit codes: 0 -- the discipline is named; 1 -- it is not.

;;; Code:

(require 'cl-lib)
(require 'yeah-acp)

(let* ((root (make-temp-file "yeah-prompt-discipline" t))
       (state (list :id "check-prompt"
                    :session nil
                    :cwd root
                    :mode "build"
                    :model "model-a"))
       (prompt (condition-case err
                   (yeah-acp--session-system-prompt state)
                 (error
                  (progn
                    (message "prompt-discipline: the prompt of a session could not be built: %s"
                             (error-message-string err))
                    nil))))
       (failures nil))
  (unless (stringp prompt)
    (push "the system prompt of a session is not a string" failures))
  (when (stringp prompt)
    (unless (string-match-p "journal-query" prompt)
      (push "the system prompt does not name the tool of the journal"
            failures))
    (unless (string-match-p "journal of that session" prompt)
      (push "the system prompt does not name the journal of the session as the source"
            failures))
    (unless (string-match-p "the evidence of what the run actually did" prompt)
      (push "the system prompt does not say what the journal is evidence of"
            failures)))
  (ignore-errors (delete-directory root t))
  (dolist (failure failures)
    (message "prompt-discipline: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-session-prompt-names-the-journal-discipline.el ends here
