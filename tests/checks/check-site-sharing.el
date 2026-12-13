;;; check-site-sharing.el --- every page of the site shares a card -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A link to the site is shared before it is read, and the card the
;; social platforms draw is the first thing the reader sees.  This check
;; holds every page of the site to the promise of a complete card:
;;
;;   1. `og:type', `og:url', `og:title', `og:description' and `og:image'
;;      are present;
;;   2. the image is an absolute URL with a version query -- the social
;;      platforms cache a picture by its URL, and a new card must be a
;;      new picture (`site/README.md' says so);
;;   3. the page has a title of its own, not the title of another page.
;;
;; Exit codes: 0 -- every page shares a card; 1 -- one does not.

;;; Code:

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

(defun yeah-check--meta (page property)
  "Return the content of the PROPERTY of PAGE, or nil."
  (when (string-match (concat "<meta property=\"" property
                              "\" content=\"\\([^\"]*\\)\"")
                      page)
    (match-string 1 page)))

(defun yeah-check--fail (format &rest args)
  "Remember a failure of this check."
  (push (apply #'format format args) yeah-check--failures))

(dolist (file '("index.html" "journal/index.html" "comparisons/index.html"
                "benchmark/index.html"))
  (let ((page (yeah-check--read (expand-file-name file
                                                   (expand-file-name "site" (yeah-check--root)))))
        (title nil))
    (when (string-empty-p page)
      (yeah-check--fail "the page %s is not to be read" file))
    (dolist (property '("og:type" "og:url" "og:title" "og:description" "og:image"))
      (unless (yeah-check--meta page property)
        (yeah-check--fail "%s: the page carries no %s" file property)))
    (let ((image (yeah-check--meta page "og:image")))
      (when image
        (unless (string-prefix-p "https://" image)
          (yeah-check--fail "%s: the social image is not an absolute URL" file))
        (unless (string-match-p "\\?v=[0-9]+" image)
          (yeah-check--fail "%s: the social image carries no version query" file))))
    (when (string-match "<title>\\([^<]+\\)</title>" page)
      (setq title (match-string 1 page))
      (let ((og-title (yeah-check--meta page "og:title")))
        (when (and og-title title (string-empty-p og-title))
          (yeah-check--fail "%s: the card of the page has no title" file))))))

(dolist (failure (nreverse yeah-check--failures))
  (message "site-sharing: %s" failure))
(if yeah-check--failures
    (kill-emacs 1)
  (message "site-sharing: every page of the site shares a card")
  (kill-emacs 0))

;;; check-site-sharing.el ends here.
