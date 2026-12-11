;;; check-site-history.el --- Back and Forward walk the windows -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; In Emacs there is no Back; on the web there is, and a visitor who
;; presses it should stay inside the frame.  A switch of a window is a
;; step of the history, and `popstate' walks the reader back to the
;; window the history names.
;;
;; This check reads `site/script.js' and holds it to that promise:
;; the frame pushes a state for every window (`pushState'), it listens
;; to `popstate' and to `hashchange', and it no longer replaces the
;; state (`replaceState') -- a reader who turns three windows and presses
;; Back once must land one window back, not outside the site.
;;
;; Exit codes: 0 -- the history of the frame is walked; 1 -- it is not.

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

(let ((script (yeah-check--read (expand-file-name "site/script.js" (yeah-check--root)))))
  (when (string-empty-p script)
    (push "site/script.js is not to be read" yeah-check--failures))
  (unless (string-match-p "pushState" script)
    (push "the frame does not push a history state" yeah-check--failures))
  (unless (string-match-p "\"popstate\"" script)
    (push "the frame does not listen to popstate" yeah-check--failures))
  (unless (string-match-p "\"hashchange\"" script)
    (push "the frame does not listen to hashchange" yeah-check--failures))
  (when (string-match-p "replaceState" script)
    (push "the frame still replaces the history state" yeah-check--failures)))

(dolist (failure (nreverse yeah-check--failures))
  (message "site-history: %s" failure))
(if yeah-check--failures
    (kill-emacs 1)
  (message "site-history: Back and Forward walk the windows")
  (kill-emacs 0))

;;; check-site-history.el ends here.
