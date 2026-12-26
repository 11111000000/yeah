;;; check-the-front-page-offers-the-mobile-build.el --- the front page offers the mobile build -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The mobile build of Yeah was reachable only through the tab of its own
;; page: a reader of the front page -- the page a link to the project
;; opens -- never learned that there is an APK.  The owner asked, on
;; 2026-12-26, for the download of the mobile build on the front page.
;;
;; This check reads the front page and the page of the mobile build and
;; holds them to three promises:
;;
;;  1. the front page carries a link to the asset of the mobile build,
;;     and its href is the href of the download button of the page of the
;;     mobile build -- one release, two doors: a release that moves moves
;;     both, or the check fails.  The asset is a release download, never
;;     a raw file (GitHub counts a release asset and never counts a raw
;;     file);
;;  2. the front page carries a link to the page of the mobile build,
;;     where the version, the checksum and the changelog live;
;;  3. the front page types no version of the mobile build of its own:
;;     the version of the APK is said once, on the page of the mobile
;;     build.
;;
;; The bite: remove the link of the front page, point it at another
;; release, or type a version beside it, and the check fails by its own
;; assertion.
;;
;; Exit codes: 0 -- the front page offers the mobile build; 1 -- it does
;; not; 2 -- the tree is not where we think.

;;; Code:

(require 'cl-lib)

(defvar yeah-check--failures nil
  "The failures this check found.")

(defvar yeah-check--blockers nil
  "The things that stopped this check before it could read a page.")

(defun yeah-check--root ()
  "Return the root of the project."
  (expand-file-name default-directory))

(defun yeah-check--read (file)
  "Return the text of FILE."
  (with-temp-buffer
    (insert-file-contents file)
    (buffer-string)))

(defun yeah-check--button-href (page)
  "The href of the download button of the page of the mobile build."
  (when (string-match "<a class=\"dl-button\" href=\"\\([^\"]+\\)\"" page)
    (match-string 1 page)))

(let* ((root (yeah-check--root))
       (front (expand-file-name "site/index.html" root))
       (mobile (expand-file-name "site/mobile/index.html" root)))
  (unless (file-readable-p front)
    (push "the tree of the repository is not where we think: there is no site/index.html"
          yeah-check--blockers))
  (unless (file-readable-p mobile)
    (push "the tree of the repository is not where we think: there is no site/mobile/index.html"
          yeah-check--blockers))
  (when (null yeah-check--blockers)
    (let* ((page (yeah-check--read front))
           (mob (yeah-check--read mobile))
           (asset (yeah-check--button-href mob)))
      (unless asset
        (push "the page of the mobile build carries no download button: the front page has nothing to offer"
              yeah-check--failures))
      (when asset
        (unless (string-match-p "releases/download/" asset)
          (push (format "the button of the page of the mobile build is not a release asset: %s" asset)
                yeah-check--failures))
        (unless (string-match-p (regexp-quote asset) page)
          (push (format "the front page does not link the asset of the mobile build (%s)" asset)
                yeah-check--failures)))
      (unless (string-match-p "<a[^>]*href=\"mobile/\"" page)
        (push "the front page does not link the page of the mobile build" yeah-check--failures))
      (when (string-match "dl-button__meta\">v\\([0-9]+\\.[0-9]+\\)" mob)
        (let ((version (match-string 1 mob)))
          ;; the words of the page, not its links: the href of the asset
          ;; carries the release in its path, and a path is not a sentence
          (when (string-match-p (concat "v" (regexp-quote version) "\\([^0-9.]\\|$\\)")
                                (replace-regexp-in-string "href=\"[^\"]*\"" "" page))
            (push (format "the front page types the version v%s of the mobile build: the version is said once, on the page of the mobile build"
                          version)
                  yeah-check--failures))))))
  (when yeah-check--failures
    (dolist (failure yeah-check--failures)
      (message "front-mobile: %s" failure))
    (kill-emacs 1))
  (when yeah-check--blockers
    (dolist (blocker yeah-check--blockers)
      (message "front-mobile: %s" blocker))
    (kill-emacs 2))
  (message "front-mobile: the front page links the asset of the mobile build and its page, and types no version of its own")
  (kill-emacs 0))

;;; check-the-front-page-offers-the-mobile-build.el ends here
