;;; check-big-lib-files-have-sections.el --- big lib files have section headers -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A file of the kernel that grew past five hundred lines carries section
;; headers (`;;;;' at the beginning of a line), so that a reader -- a person
;; or an agent -- can see its parts without reading it whole.  The Emacs
;; convention is old and native: `outline-mode', `imenu' and every careful
;; kernel file of Emacs use the same four-semicolon line.
;;
;; The check walks `lib/yeah-*.el', counts the lines of every file, and
;; refuses a file that passed the line bound and carries no section header.
;; The bound is five hundred lines: under it a file is one screen of
;; scrolling, over it a reader needs navigation.
;;
;; The check refuses to be vacuous: a directory that holds no file at all
;; is a failure, and not a pass -- a check that read nothing proved
;; nothing.
;;
;; Exit codes: 0 -- every big file has sections; 1 -- some file does not,
;; or lib/ held no file to read.

;;; Code:

(require 'cl-lib)

(defun yeah-check--line-count (file)
  "Return the number of lines of FILE."
  (with-temp-buffer
    (insert-file-contents file)
    (count-lines (point-min) (point-max))))

(defun yeah-check--section-p (file)
  "Return non-nil when FILE carries a section header."
  (with-temp-buffer
    (insert-file-contents file)
    (save-excursion
      (goto-char (point-min))
      (re-search-forward "^;;;; " nil t))))

(let ((files (directory-files "lib" t "^[a-z][a-z-]*\\.el\\'"))
      (failures nil))
  (unless files
    (push "lib/ holds no file: the check read nothing, so it proves nothing"
          failures))
  (dolist (file files)
    (let ((lines (yeah-check--line-count file)))
      (when (> lines 500)
        (unless (yeah-check--section-p file)
          (push (format "%s: %d lines and no ;;;; section header"
                        (file-name-nondirectory file) lines)
                failures)))))
  (dolist (failure failures)
    (message "sections: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-big-lib-files-have-sections.el ends here
