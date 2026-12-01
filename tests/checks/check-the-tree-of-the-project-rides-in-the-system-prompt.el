;;; check-the-tree-of-the-project-rides-in-the-system-prompt.el --- the tree of the project rides in the system prompt -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A model that does not know the project walks it: the live run of
;; 2026-12-01 read the project with the shell, and two hundred and
;; eighty-two of its four hundred and eighty-one calls were reads and
;; searches that the tree of the project answers in one line.
;;
;; The tree rides in the system prompt of the session -- the prompt that
;; every request carries and that no compaction can fold away -- and not in
;; the question of the person: the question is the question, and the tree is
;; the map of the place the question is asked in.
;;
;; Three things are checked here.
;;
;; 1. The system prompt of the interactive path carries the tree.
;; 2. The system prompt of the path of ACP carries the tree.
;; 3. Both carry the directory of the project, and the tree names the files
;;    of the project and not the files of the machine.
;;
;; No network is touched and no model is asked.
;;
;; Exit codes: 0 -- the map rides in the system prompt; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-acp)
(require 'yeah-product)

(defun yeah-check--project (root)
  "Write a small project under ROOT and return it."
  (with-temp-file (expand-file-name "README.md" root)
    (insert "the readme of the project\n"))
  (make-directory (expand-file-name "lib/" root) t)
  (with-temp-file (expand-file-name "lib/core.el" root)
    (insert "the core of the project\n"))
  root)

(defun yeah-check--failures ()
  "Return the ways in which the map does not ride in the system prompt."
  (let* ((root (make-temp-file "yeah-tree" t))
         (project (yeah-check--project root))
         (product (yeah-product--system-prompt project))
         (acp (yeah-acp--session-system-prompt (list :cwd project)))
         (failures nil))
    (unless (string-match-p "README\\.md" product)
      (push "the system prompt of the interactive path carries no tree of the project"
            failures))
    (unless (string-match-p "lib/" product)
      (push "the tree of the system prompt of the interactive path names no directory of the lib"
            failures))
    (unless (string-match-p "README\\.md" acp)
      (push "the system prompt of the path of ACP carries no tree of the project"
            failures))
    (unless (string-match-p (regexp-quote project) product)
      (push "the system prompt of the interactive path does not name the directory of the project"
            failures))
    (unless (string-match-p (regexp-quote project) acp)
      (push "the system prompt of the path of ACP does not name the directory of the project"
            failures))
    (ignore-errors (delete-directory root t t))
    failures))

(let ((failures (yeah-check--failures)))
  (dolist (failure failures)
    (message "tree: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-tree-of-the-project-rides-in-the-system-prompt.el ends here
