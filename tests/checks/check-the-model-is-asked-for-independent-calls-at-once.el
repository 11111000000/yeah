;;; check-the-model-is-asked-for-independent-calls-at-once.el --- the model is asked for independent calls at once -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The calls of one answer run at the same time: the harness has a scheduler,
;; and the tools that do not touch the same resource do not wait for each
;; other.  A model that asks for one read at a time pays a turn for every
;; read, and thirty-six percent of the answers of the live run of 2026-12-01
;; carried exactly one call.
;;
;; The system prompt asks the model to ask for independent calls at once.
;; The prompt travels with every request, so the ask is in front of the model
;; before its first thought.
;;
;; Two things are checked here.
;;
;; 1. The system prompt of the interactive path asks for it.
;; 2. The system prompt of the path of ACP asks for it.
;;
;; No network is touched and no model is asked.
;;
;; Exit codes: 0 -- the model is asked; 1 -- it is not.

;;; Code:

(require 'cl-lib)
(require 'yeah-acp)
(require 'yeah-product)

(defconst yeah-check--ask "Ask for independent calls in one answer"
  "The words of the ask that the system prompt must carry.")

(defun yeah-check--project (root)
  "Write a small project under ROOT and return it."
  (with-temp-file (expand-file-name "README.md" root)
    (insert "the readme of the project"))
  root)

(defun yeah-check--failures ()
  "Return the ways in which the model is not asked for independent calls."
  (let* ((root (make-temp-file "yeah-batch" t))
         (project (yeah-check--project root))
         (product (yeah-product--system-prompt project))
         (acp (yeah-acp--session-system-prompt (list :cwd project)))
         (failures nil))
    (unless (string-match-p (regexp-quote yeah-check--ask) product)
      (push "the system prompt of the interactive path does not ask for independent calls at once"
            failures))
    (unless (string-match-p (regexp-quote yeah-check--ask) acp)
      (push "the system prompt of the path of ACP does not ask for independent calls at once"
            failures))
    (ignore-errors (delete-directory root t t))
    failures))

(let ((failures (yeah-check--failures)))
  (dolist (failure failures)
    (message "batch: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-model-is-asked-for-independent-calls-at-once.el ends here
