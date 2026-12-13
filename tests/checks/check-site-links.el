;;; check-site-links.el --- every internal link of the site resolves -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The site has no build step, which means that nothing keeps its links
;; in step with its files: a page can be renamed while another page
;; still points at the old name, and an anchor can be renamed while a
;; tab still points at the old id.  This check reads the three pages of
;; the site and holds every local target to the truth:
;;
;;   1. a link that names a file names a file that exists -- from the
;;      secondary pages the `../' paths are resolved against the
;;      directory of the page that carries them;
;;   2. a link that names a directory names a directory that carries an
;;      `index.html' -- a directory without a page is a door that opens
;;      onto a listing;
;;   3. a link that names an anchor names an id that exists -- in the
;;      same page, or in the page the link turns to.
;;
;; Links to other sites are left alone: this check is about this
;; repository.  The query of a link is not a part of the name of a file
;; (`assets/og.png?v=2' asks for `assets/og.png').
;;
;; Exit codes: 0 -- every internal link resolves; 1 -- one does not.

;;; Code:

(require 'cl-lib)

(defvar yeah-check--failures nil
  "The failures this check found.")

(defun yeah-check--root ()
  "Return the root of the project."
  (expand-file-name default-directory))

(defun yeah-check--read (file)
  "Return the text of FILE, or the empty string when it cannot be read."
  (if (file-readable-p file)
      (with-temp-buffer
        (insert-file-contents file)
        (buffer-string))
    ""))

(defun yeah-check--ids (text)
  "Return the ids the TEXT defines."
  (let ((ids nil)
        (start 0))
    (while (string-match "id=\"\\([^\"]+\\)\"" text start)
      (push (match-string 1 text) ids)
      (setq start (match-end 0)))
    ids))

(defun yeah-check--links (text)
  "Return the local targets the TEXT points at, with their anchors."
  (let ((targets nil)
        (start 0))
    (while (string-match "href=\"\\([^\"]+\\)\"" text start)
      (let ((href (match-string 1 text)))
        (unless (or (string-prefix-p "http" href)
                    (string-prefix-p "//" href)
                    (string-prefix-p "mailto:" href)
                    (string-prefix-p "data:" href))
          (push href targets)))
      (setq start (match-end 0)))
    (delete-dups (nreverse targets))))

(defun yeah-check--split (target)
  "Return (FILE ANCHOR) of TARGET: the file it names and its anchor."
  (let ((query (if (string-match "\\?" target) (match-beginning 0) nil))
        (hash (if (string-match "#" target) (match-beginning 0) nil))
        (cut (or (string-match "[?#]" target) (length target))))
    (list (substring target 0 cut)
          (if (and hash (< hash (length target)))
              (substring target (1+ hash))
            nil))))

(defun yeah-check--fail (format &rest args)
  "Remember a failure of this check."
  (push (apply #'format format args) yeah-check--failures))

(dolist (file '("index.html" "journal/index.html" "comparisons/index.html"
                "benchmark/index.html"))
  (let* ((page (yeah-check--read (expand-file-name file (expand-file-name "site" (yeah-check--root)))))
         (dir (expand-file-name (or (file-name-directory file) "./")
                                (expand-file-name "site" (yeah-check--root))))
         (page-ids (yeah-check--ids page)))
    (when (string-empty-p page)
      (yeah-check--fail "the page %s is not to be read" file))
    (dolist (href (yeah-check--links page))
      (let* ((parts (yeah-check--split href))
             (file-part (nth 0 parts))
             (anchor (nth 1 parts))
             (target-file (if (string-empty-p file-part)
                              dir
                            (expand-file-name file-part dir))))
        (cond
         ((and (string-empty-p file-part) anchor)
          (unless (member anchor page-ids)
            (yeah-check--fail "%s: #%s names no id of the page" file anchor)))
         ((string-suffix-p "/" file-part)
          (unless (file-directory-p target-file)
            (yeah-check--fail "%s: %s names no directory" file href))
          (unless (file-exists-p (expand-file-name "index.html" target-file))
            (yeah-check--fail "%s: %s names a directory without a page" file href)))
         (t
          (unless (file-exists-p target-file)
            (yeah-check--fail "%s: %s names no file" file href))
          (when anchor
            (unless (member anchor (yeah-check--ids (yeah-check--read target-file)))
              (yeah-check--fail "%s: %s names no id of %s" file href file-part)))))))))

(dolist (failure (nreverse yeah-check--failures))
  (message "site-links: %s" failure))
(if yeah-check--failures
    (kill-emacs 1)
  (message "site-links: every internal link of the site resolves")
  (kill-emacs 0))

;;; check-site-links.el ends here.
