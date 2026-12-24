;;; check-site-type.el --- the site wears the type the owner chose -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; On 2026-12-24 the owner chose the type of Yeah: Fira Code and Fira
;; Sans, everywhere.  The site claims to follow (`docs/SITE-DESIGN.md`),
;; and a claim without a control is a comment -- so this check holds the
;; stylesheet to the choice:
;;
;;   1. every face names a Fira family and a file the site carries, and
;;      declares the unicode-range that makes a page fetch only what it
;;      shows;
;;   2. the three measured subsets -- latin, cyrillic, greek -- ship for
;;      both faces, and no shipped file is named by no face;
;;   3. a Cyrillic letter is inside a shipped range: the Russian pages
;;      read in the site's type and not in the reader's system font;
;;   4. every rule that wears the mono stack turns the code ligatures
;;      off: what a person reads is what a person would copy;
;;   5. the two OFL licenses travel with the fonts.
;;
;; Exit codes: 0 -- the site wears the chosen type; 1 -- it does not.

;;; Code:

(require 'cl-lib)

(defvar yeah-check-type--failures nil
  "The failures this check found.")

(defun yeah-check-type--fail (format &rest args)
  "Remember a failure of this check."
  (push (apply #'format format args) yeah-check-type--failures))

(let* ((root (expand-file-name default-directory))
       (fonts (expand-file-name "site/assets/fonts" root))
       (css (with-temp-buffer
              (insert-file-contents (expand-file-name "site/styles.css" root))
              (buffer-string)))
       (blocks nil)
       (start 0)
       (mono-rules 0))
  (when (string-empty-p css)
    (yeah-check-type--fail "site/styles.css is not to be read"))
  (when (string-match-p "IBM Plex" css)
    (yeah-check-type--fail "the stylesheet still names IBM Plex"))
  ;; 1. the faces
  (while (string-match "@font-face {\\([^}]*\\)}" css start)
    (let ((block (match-string 1 css))
          (next (match-end 0)))
      (push block blocks)
      (let ((family (when (string-match "font-family: \"\\([^\"]+\\)\"" block)
                      (match-string 1 block)))
            (url (when (string-match "url(\"\\([^\"]+\\)\")" block)
                   (match-string 1 block))))
        (unless (member family '("Fira Sans" "Fira Code"))
          (yeah-check-type--fail "a face names %S, not a Fira family" family))
        (unless (and url (file-exists-p (expand-file-name url
                                                          (expand-file-name "site" root))))
          (yeah-check-type--fail "the %s face names %S and the site carries no such file"
                                 family url))
        (unless (string-match-p "unicode-range: [^;]+;" block)
          (yeah-check-type--fail "the %s face %s declares no unicode-range" family url)))
      (setq start next)))
  ;; 2. the three measured subsets, and no dead weight
  (dolist (slug '("fira-sans" "fira-code"))
    (dolist (subset '("latin" "cyrillic" "greek"))
      (unless (file-exists-p (expand-file-name (format "%s-%s-400.woff2" slug subset) fonts))
        (yeah-check-type--fail "%s carries no %s subset" slug subset))))
  (dolist (file (directory-files fonts nil "\\.woff2\\'"))
    (unless (string-match-p (regexp-quote file) css)
      (yeah-check-type--fail "%s is shipped and no face names it" file)))
  ;; 3. Cyrillic ships
  (unless (cl-some (lambda (block)
                     (and (string-match "unicode-range: \\([^;]+\\);" block)
                          (string-match-p "U\\+0400-045F\\|U\\+0410" (match-string 1 block))))
                   blocks)
    (yeah-check-type--fail
     "no shipped subset covers U+0410: the Russian pages fall to the system font"))
  ;; 4. the ligatures: every rule that wears the mono stack turns them off
  (setq start 0)
  (while (string-match "{[^{}]*}" css start)
    (let ((rule (match-string 0 css))
          (next (match-end 0)))
      (when (string-match-p "font-family: var(--font-mono);" rule)
        (setq mono-rules (1+ mono-rules))
        (unless (string-match-p "font-variant-ligatures: none;" rule)
          (yeah-check-type--fail "a rule wears the mono stack and leaves its ligatures on: %s"
                                 (truncate-string-to-width (string-trim rule) 60))))
      (setq start next)))
  (when (< mono-rules 20)
    (yeah-check-type--fail "the check read %d mono rules; the stylesheet was measured at 51" mono-rules))
  ;; 5. the licenses
  (dolist (license '("OFL-FiraCode.txt" "OFL-FiraSans.txt"))
    (unless (file-exists-p (expand-file-name license fonts))
      (yeah-check-type--fail "%s does not travel with the fonts" license)))

  (if yeah-check-type--failures
      (progn
        (dolist (failure (nreverse yeah-check-type--failures))
          (message "site type: %s" failure))
        (kill-emacs 1))
    (message "site type: %d faces, %d mono rules with their ligatures off"
             (length blocks) mono-rules)
    (kill-emacs 0)))

;;; check-site-type.el ends here
