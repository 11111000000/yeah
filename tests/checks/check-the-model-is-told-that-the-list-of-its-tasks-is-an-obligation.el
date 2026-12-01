;;; check-the-model-is-told-that-the-list-of-its-tasks-is-an-obligation.el --- the model is told that the list of its tasks is an obligation -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The list of the tasks of a run is an obligation: when every task of it is
;; done and the model asks for another tool, the run asks for the report
;; instead of another call (the claim `the-list-of-the-run-is-an-obligation').
;; A model that does not know that writes no list, and a model that writes a
;; list and does not keep it current has a list that lies.
;;
;; The system prompt tells the model both things: it writes the list before
;; the work that takes more than one step, and it keeps the list current.
;;
;; Two things are checked here.
;;
;; 1. The system prompt of the interactive path says so.
;; 2. The system prompt of the path of ACP says so.
;;
;; No network is touched and no model is asked.
;;
;; Exit codes: 0 -- the model is told; 1 -- it is not.

;;; Code:

(require 'cl-lib)
(require 'yeah-acp)
(require 'yeah-product)

(defconst yeah-check--list-ask
  "Before the work that takes more than one step, write the list of the tasks"
  "The words of the ask that the system prompt must carry.")

(defun yeah-check--project (root)
  "Write a small project under ROOT and return it."
  (with-temp-file (expand-file-name "README.md" root)
    (insert "the readme of the project"))
  root)

(defun yeah-check--failures ()
  "Return the ways in which the model is not told about the list."
  (let* ((root (make-temp-file "yeah-obligation" t))
         (project (yeah-check--project root))
         (product (yeah-product--system-prompt project))
         (acp (yeah-acp--session-system-prompt (list :cwd project)))
         (failures nil))
    (unless (string-match-p (regexp-quote yeah-check--list-ask) product)
      (push "the system prompt of the interactive path does not ask for the list of the tasks"
            failures))
    (unless (string-match-p (regexp-quote yeah-check--list-ask) acp)
      (push "the system prompt of the path of ACP does not ask for the list of the tasks"
            failures))
    (ignore-errors (delete-directory root t t))
    failures))

(let ((failures (yeah-check--failures)))
  (dolist (failure failures)
    (message "obligation: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-model-is-told-that-the-list-of-its-tasks-is-an-obligation.el ends here
