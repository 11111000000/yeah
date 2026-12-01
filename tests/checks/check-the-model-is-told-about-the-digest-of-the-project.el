;;; check-the-model-is-told-about-the-digest-of-the-project.el --- the model is told about the digest of the project -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The tool `project-digest' answers in one call what dozens of reads answer:
;; the tree of the project, the head of the documents that describe it and the
;; standing specification it holds.  A model that does not know the tool
;; walks the project by hand; the live run of 2026-12-01 called the digest
;; once in a hundred and forty-three calls of the shell.
;;
;; The system prompt names the tool.  The prompt travels with every request,
;; so the name is in front of the model before its first thought.
;;
;; Two things are checked here.
;;
;; 1. The system prompt of the interactive path names the digest.
;; 2. The system prompt of the path of ACP names it too.
;;
;; No network is touched and no model is asked.
;;
;; Exit codes: 0 -- the model is told; 1 -- it is not.

;;; Code:

(require 'cl-lib)
(require 'yeah-acp)
(require 'yeah-product)

(defun yeah-check--failures ()
  "Return the ways in which the model is not told about the digest."
  (let* ((root (make-temp-file "yeah-digest" t))
         (product (yeah-product--system-prompt root))
         (acp (yeah-acp--session-system-prompt (list :cwd root)))
         (failures nil))
    (unless (string-match-p "project-digest" product)
      (push "the system prompt of the interactive path does not name the digest of the project"
            failures))
    (unless (string-match-p "project-digest" acp)
      (push "the system prompt of the path of ACP does not name the digest of the project"
            failures))
    (ignore-errors (delete-directory root t t))
    failures))

(let ((failures (yeah-check--failures)))
  (dolist (failure failures)
    (message "digest: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-model-is-told-about-the-digest-of-the-project.el ends here
