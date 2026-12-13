;;; check-site-windows.el --- the frame sees every window -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A window of the site is a section that carries `data-buffer'.  The
;; frame collects exactly those (`.buffer__content section[data-buffer]'
;; in `site/script.js'), and a window the frame cannot see is a window
;; that has no tab, no Buffers entry and no place in the mode line: the
;; paper of the journal was such a window, an <article> the selector
;; walked past.
;;
;; This check promises, for every page of the site:
;;
;;   1. no element other than a <section> carries `data-buffer' together
;;      with the face of a window -- the paper case is the control;
;;   2. every window of the page has a tab that names it, so the window
;;      is reachable and the mode line can follow the reader into it.
;;
;; Exit codes: 0 -- the frame sees every window; 1 -- it does not.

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

(defun yeah-check--page (name)
  "Return the text of the page NAME of the site."
  (yeah-check--read (expand-file-name name (expand-file-name "site" (yeah-check--root)))))

(defun yeah-check--fail (format &rest args)
  "Remember a failure of this check."
  (push (apply #'format format args) yeah-check--failures))

(dolist (file '("index.html" "journal/index.html" "comparisons/index.html"
                "benchmark/index.html"))
  (let ((page (yeah-check--page file))
        (names nil)
        (start 0))
    (when (string-empty-p page)
      (yeah-check--fail "the page %s is not to be read" file))
    ;; a window is a section; anything else that carries data-buffer is a
    ;; window the frame walks past
    (while (string-match "<\\([a-z]+\\)[^>]*class=\"window[^>]*data-buffer=\"\\([^\"]*\\)\"" page start)
      (unless (string= (match-string 1 page) "section")
        (yeah-check--fail "%s: the window %s is a <%s>, not a section"
                          file (match-string 2 page) (match-string 1 page)))
      (push (match-string 2 page) names)
      (setq start (match-end 0)))
    (dolist (name (delete-dups (nreverse names)))
      (unless (string-match-p (concat "class=\"tab[^\"]*\"[^>]*data-buffer=\""
                                      (regexp-quote name) "\"")
                              page)
        (yeah-check--fail "%s: the window %s has no tab" file name)))))

(dolist (failure (nreverse yeah-check--failures))
  (message "site-windows: %s" failure))
(if yeah-check--failures
    (kill-emacs 1)
  (message "site-windows: the frame sees every window")
  (kill-emacs 0))

;;; check-site-windows.el ends here.
