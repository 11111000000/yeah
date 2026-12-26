;;; check-site-help.el --- the Help menu tells the truth -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The Help menu keeps the shape of the Emacs 30.2 menu, and a label
;; that names one thing while pointing at another is a lie that costs
;; the trust the frame lives on.  This check holds the three items of
;; the Help menu and the `find-file' command to the truth:
;;
;;   1. the tutorial of the frame is named for the frame (`Yeah
;;      Tutorial'), and the packages of Emacs are found where Emacs
;;      finds them (ELPA);
;;   2. `About Emacs' is `About Yeah' -- the target is the about window
;;      of the site, and the label says so;
;;   3. `C-x C-f' opens the File menu: the files of the frame are the
;;      files of the repository, and the command and the keybindings
;;      text agree on it.
;;
;; Exit codes: 0 -- the labels and the targets agree; 1 -- they do not.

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

(let ((page (yeah-check--read (expand-file-name "site/index.html" (yeah-check--root))))
      (reference (yeah-check--read (expand-file-name "site/reference/index.html" (yeah-check--root))))
      (script (yeah-check--read (expand-file-name "site/script.js" (yeah-check--root)))))
  (when (string-empty-p page)
    (push "site/index.html is not to be read" yeah-check--failures))
  (unless (string-match-p "<a role=\"menuitem\" href=\"reference/#keys\">Yeah Tutorial</a>" page)
    (push "the tutorial of the frame is not named Yeah Tutorial" yeah-check--failures))
  (unless (string-match-p "<a role=\"menuitem\" href=\"https://elpa\\.gnu\\.org/\"" page)
    (push "Find Emacs Packages does not point at ELPA" yeah-check--failures))
  (unless (string-match-p "<a role=\"menuitem\" href=\"#about\">About Yeah</a>" page)
    (push "the about window is not named About Yeah" yeah-check--failures))
  (when (string-match-p ">Emacs Tutorial</a>" page)
    (push "the tutorial of the frame is still named Emacs Tutorial" yeah-check--failures))
  (when (string-match-p ">About Emacs</a>" page)
    (push "the about window is still named About Emacs" yeah-check--failures))
  (when (string-empty-p script)
    (push "site/script.js is not to be read" yeah-check--failures))
  (unless (string-match-p "\"find-file\": {[[:space:]]*\n[[:space:]]*describe: \"Open the File menu of the frame\"" script)
    (push "find-file does not open the File menu" yeah-check--failures))
  (unless (string-match-p "run: function () { openFileMenu(); }" script)
    (push "the find-file command is not bound to openFileMenu" yeah-check--failures))
  (when (string-empty-p reference)
    (push "site/reference/index.html is not to be read: the keys of the frame live there since 2026-12-26" yeah-check--failures))
  (unless (string-match-p "C-x C-f</kbd></dt><dd>Find file: the File menu of the frame" reference)
    (push "the keybindings text does not say what C-x C-f does" yeah-check--failures)))

(dolist (failure (nreverse yeah-check--failures))
  (message "site-help: %s" failure))
(if yeah-check--failures
    (kill-emacs 1)
  (message "site-help: the labels and the targets agree")
  (kill-emacs 0))

;;; check-site-help.el ends here.
