;;; check-lib-passes-checkdoc.el --- the docstrings of lib follow the conventions -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The docstrings of the kernel are read by three readers: a person who
;; wants to know what a function does, `M-x apropos' and the help system,
;; and the model of a session that reads the description of a tool.  The
;; conventions of Emacs are what those three expect: the first line is a
;; complete sentence in the imperative, every argument is named in upper
;; case, a sentence ends with two spaces, a parenthesis that opens a line
;; is escaped, and a message starts with a capital letter.
;;
;; The check runs `checkdoc' over every file of `lib/' and refuses a
;; diagnostic.  The waves 158 to 167 paid the debt of three hundred
;; fifty-four diagnostics; this check is what keeps the debt from coming
;; back, and its control breaks one docstring to prove that the check can
;; see it.
;;
;; Exit codes: 0 -- every docstring of lib/ follows the conventions;
;; 1 -- one of them does not.

;;; Code:

(require 'checkdoc)
(require 'cl-lib)

(let ((failures nil)
      (diagnostics (get-buffer-create "*yeah-checkdoc-claim*")))
  (dolist (file (directory-files "lib" t "^[a-z][a-z-]*\\.el\\'"))
    ;; The file is visited, not inserted into a temporary buffer: the
    ;; diagnostics of checkdoc name the buffer of the file, and a buffer
    ;; without a file name prints as `#<buffer  *temp*>' -- with spaces,
    ;; which the search below refuses.  A visited file prints as the file
    ;; name, and the diagnostics are found and counted.
    (let ((buf (find-file-noselect file)))
      (with-current-buffer diagnostics
        (let ((inhibit-read-only t))
          (erase-buffer)))
      (setq checkdoc-diagnostic-buffer (buffer-name diagnostics))
      (with-current-buffer buf
        (checkdoc-current-buffer t))
      (with-current-buffer diagnostics
        ;; checkdoc writes a banner of its own into the buffer of the
        ;; diagnostics; a real diagnostic is a line of the shape
        ;; FILE:LINE: MESSAGE, and only those lines are a failure.
        (goto-char (point-min))
        (while (re-search-forward "^\\([^ \n]+:[0-9]+: .*\\)$" nil t)
          (push (format "%s: %s" (file-name-nondirectory file)
                        (string-trim (match-string 1)))
                failures)))
    (kill-buffer buf)))
  (dolist (failure failures)
    (message "checkdoc: %s" failure))
  (kill-emacs (if failures 1 0)))

;;; check-lib-passes-checkdoc.el ends here
