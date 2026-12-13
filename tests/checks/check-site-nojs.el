;;; check-site-nojs.el --- the frame navigates without JavaScript -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A frame that needs JavaScript to open its menus is a picture of a
;; frame.  This check holds the site to the promise that the frame
;; navigates without any script:
;;
;;   1. every menu is a native disclosure -- a <details> whose summary
;;      wears the face of the menu bar, not a button that waits for a
;;      class from a script;
;;   2. every tab is a real link -- an <a> with an href, not a <button>
;;      that would be dead chrome without the script.  The `+' of the
;;      tab bar is the one exception: it is a command, and a command
;;      without a script is honestly absent.
;;
;; The bite: turn one menu back into a button, or one tab back into a
;; button, and the check fails by its own assertion.
;;
;; Exit codes: 0 -- the frame navigates without JavaScript; 1 -- it does not.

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

(defun yeah-check--count (regexp string)
  "Return the number of matches of REGEXP in STRING."
  (let ((start 0)
        (n 0))
    (while (string-match regexp string start)
      (setq n (1+ n)
            start (match-end 0)))
    n))

(defun yeah-check--all-matches (regexp string)
  "Return the matches of REGEXP in STRING, in order."
  (let ((start 0)
        (found nil))
    (while (string-match regexp string start)
      (push (match-string 0 string) found)
      (setq start (match-end 0)))
    (nreverse found)))

(defun yeah-check--fail (format &rest args)
  "Remember a failure of this check."
  (push (apply #'format format args) yeah-check--failures))

(dolist (file '("index.html" "journal/index.html" "comparisons/index.html"
                "benchmark/index.html"))
  (let ((page (yeah-check--page file))
        (menus 0) (details 0) (titles 0) (buttons 0))
    (when (string-empty-p page)
      (yeah-check--fail "the page %s is not to be read" file))
    (setq menus (yeah-check--count "class=\"menu\" data-menu=" page)
          details (yeah-check--count "<details class=\"menu\" data-menu=" page)
          titles (yeah-check--count "<summary class=\"menu__title\"" page)
          buttons (yeah-check--count "<button[^>]*class=\"menu__title\"" page))
    (unless (and (= menus details) (= menus titles) (zerop buttons))
      (yeah-check--fail "%s: %d menus, %d disclosures, %d summaries, %d title buttons"
                        file menus details titles buttons))
    (dolist (tab (yeah-check--all-matches "<\\(a\\|button\\)[^>]*class=\"tab\"[^>]*>" page))
      (unless (or (string-prefix-p "<a" tab)
                  (string-match-p "tab--new" tab))
        (yeah-check--fail "%s: a tab of the page is not a link: %.60s" file tab)))
    (dolist (tab (yeah-check--all-matches "<a[^>]*class=\"tab\"[^>]*>" page))
      (unless (string-match-p "href=\"[^\"]+\"" tab)
        (yeah-check--fail "%s: a tab of the page has no href: %.60s" file tab)))))

(dolist (failure (nreverse yeah-check--failures))
  (message "site-nojs: %s" failure))
(if yeah-check--failures
    (kill-emacs 1)
  (message "site-nojs: the frame navigates without JavaScript")
  (kill-emacs 0))

;;; check-site-nojs.el ends here.
