;;; check-site-faces.el --- the faces of the frame equal the measurement -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The site is a GNU Emacs frame, and every colour of it claims to be a
;; face of Emacs 30.2.  A claim without a control is a comment, and a
;; value without a measurement is a memory -- so this check holds the
;; stylesheet to the values that were measured out of the installed
;; Emacs 30.2 and its own sources, and fails on the day any of them
;; drifts:
;;
;;   1. the tab bar is grey85/black in the default theme and #313131
;;      in modus-vivendi (`bg-tab-bar' of the shipped palette);
;;   2. the tab line wears the tab-line face -- grey85/black, a row of
;;      0.9 of the tab bar (the face asks :height 0.9); modus names no
;;      separate tab-line value, and the site reuses bg-tab-bar there;
;;   3. the inactive tab wears tab-bar-tab-inactive -- grey75 in the
;;      default theme, the palette's bg-mode-line-inactive (#2d2d2d)
;;      in modus;
;;   4. the raised edges of the selected tab are the measured
;;      released-button edges: grey90 above, #737373 below;
;;   5. the frame stacks menu bar, tab bar, tab line, header line --
;;      the header line sits under the tab line, and the script counts
;;      the tab line into the height of the chrome.
;;
;; The bite: change any measured value in the stylesheet, or drop the
;; tab line from the chrome, and the check fails by its own assertion.
;;
;; Exit codes: 0 -- the faces equal the measurement; 1 -- they do not.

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

(defun yeah-check--fail (format &rest args)
  "Remember a failure of this check."
  (push (apply #'format format args) yeah-check--failures))

(let* ((root (yeah-check--root))
       (css (yeah-check--read (expand-file-name "site/styles.css" root)))
       (js (yeah-check--read (expand-file-name "site/script.js" root))))
  (when (string-empty-p css)
    (yeah-check--fail "site/styles.css is not to be read"))
  ;; the light theme: the faces of a stock Emacs, measured
  (dolist (needle '("--face-tab-bar-bg: #d9d9d9"
                    "--face-tab-line-bg: #d9d9d9"
                    "--face-tab-inactive-bg: #bfbfbf"
                    "--tab-raise-light: #e6e6e6"
                    "--tab-raise-dark: #737373"))
    (unless (string-match-p (regexp-quote needle) css)
      (yeah-check--fail "the light theme lost %s" needle)))
  ;; the dark theme: the palette of modus-vivendi
  (dolist (needle '("--face-tab-bar-bg: #313131"
                    "--face-tab-line-bg: #313131"
                    "--face-tab-inactive-bg: #2d2d2d"
                    "--tab-raise-light: #646464"
                    "--tab-raise-dark: #000000"))
    (unless (string-match-p (regexp-quote needle) css)
      (yeah-check--fail "the dark theme lost %s" needle)))
  ;; the tab line is 0.9 of the tab bar, and it sits over the header line
  (unless (string-match-p "--h-tabline: 24px" css)
    (yeah-check--fail "the tab line lost its 0.9 height (--h-tabline: 24px)"))
  (unless (string-match-p (regexp-quote "top: calc(var(--h-menu) + var(--h-tab) + var(--h-tabline));") css)
    (yeah-check--fail "the header line does not sit under the tab line"))
  ;; the script counts the tab line into the chrome
  (unless (string-match-p (regexp-quote
                           "[\".menu-bar\", \".tab-bar\", \".tab-line\", \".header-line\"]")
                          js)
    (yeah-check--fail "the script does not count the tab line into the chrome")))

(dolist (failure (nreverse yeah-check--failures))
  (message "site-faces: %s" failure))
(if yeah-check--failures
    (kill-emacs 1)
  (message "site-faces: the faces equal the measurement")
  (kill-emacs 0))

;;; check-site-faces.el ends here
