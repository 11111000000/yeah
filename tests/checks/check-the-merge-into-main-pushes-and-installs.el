;;; check-the-merge-into-main-pushes-and-installs.el --- the merge into main -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A merge into main is the authorization for the push that follows it and for
;; the installation of the merged code.  The rule is written in the entry
;; point of the repository (AGENTS.md) and in the practices
;; (docs/ENGINEERING.md), and it names three steps: the push of the merge,
;; the update of the installed copy of the core, and the restart of the core
;; of the orchestrator.
;;
;; A rule that nobody can follow is a wish.  The check reads the two
;; documents and asserts that the three steps are named in both of them, and
;; that the section of the entry point carries them too.
;;
;; The control of the claim takes the push out of the rule of the entry
;; point: the check then fails by its own assertion.
;;
;; Exit codes: 0 -- the merge into main pushes and installs; 1 -- it does
;; not.

;;; Code:

(require 'cl-lib)

(defun yeah-check--root ()
  "Return the root of the repository of the check.
The root is the directory that holds the entry point of the repository: the
check walks up from the file of itself until it finds it."
  (let ((dir (file-name-directory
              (expand-file-name (or load-file-name buffer-file-name)))))
    (while (and (not (file-exists-p (expand-file-name "AGENTS.md" dir)))
                (not (equal dir (directory-file-name dir))))
      (setq dir (file-name-directory (directory-file-name dir))))
    dir))

(defun yeah-check--read (relative)
  "Return the text of the file RELATIVE of the repository."
  (with-temp-buffer
    (insert-file-contents (expand-file-name relative (yeah-check--root)))
    (buffer-string)))

(defun yeah-check--section (text heading)
  "Return the part of TEXT under the heading HEADING, or nil.
The part ends at the next heading that is not inside a block of code: the
comments of a block of commands look like headings of Markdown, and a
section that ends at the first comment of its own block is a section of one
line."
  (let* ((lines (split-string text "\n"))
         (start (cl-position-if (lambda (line) (string-prefix-p heading line))
                                lines))
         (fence nil))
    (when start
      (let ((end (cl-position-if
                  (lambda (line)
                    (when (string-prefix-p "```" line)
                      (setq fence (not fence)))
                    (and (not fence)
                         (> (length line) (length heading))
                         (string-prefix-p "#" line)
                         (not (string-prefix-p heading line))))
                  (nthcdr start lines))))
        (mapconcat #'identity (cl-subseq lines start (if end (+ start end)
                                                        (length lines)))
                   "\n")))))

(defun yeah-check--steps (text)
  "Return the three steps of the rule that TEXT names.
The push, the installation and the restart are three facts about the text,
and a rule that names two of them is not the rule."
  (list (and (string-match-p "git push origin main" text) t)
        (and (string-match-p "yeah-autoloads\\.el" text) t)
        (and (string-match-p "yeah-acp-serve" text) t)))

(defun yeah-check--report (name text failures)
  "Push the failures of the steps of TEXT into FAILURES and return them."
  (let ((steps (yeah-check--steps text)))
    (unless (cl-every (lambda (step) step) steps)
      (push (format "%s does not name the three steps of the rule: the push %S, the installation %S, the restart %S"
                    name (nth 0 steps) (nth 1 steps) (nth 2 steps))
            failures))
    failures))

(let ((failures nil)
      (agents (yeah-check--read "AGENTS.md"))
      (engineering (yeah-check--read "docs/ENGINEERING.md")))
  (setq failures (yeah-check--report "AGENTS.md" agents failures))
  (setq failures (yeah-check--report "docs/ENGINEERING.md" engineering failures))
  (let ((section (yeah-check--section agents "### The merge into main")))
    (unless section
      (push "AGENTS.md has no section named The merge into main" failures))
    (when section
      (setq failures
            (yeah-check--report "the section of AGENTS.md" section failures))))
  (unless (yeah-check--section engineering "## 12. The merge into main")
    (push "docs/ENGINEERING.md has no section 12 about the merge into main"
          failures))
  (dolist (failure failures)
    (message "merge: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-merge-into-main-pushes-and-installs.el ends here
