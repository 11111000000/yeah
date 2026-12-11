;;; check-lib-passes-relint.el --- the regexps of lib pass relint -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The kernel is a pipeline of text: it reads and writes regexp
;; arguments of its own tools, of journal queries and of the answers of
;; the model.  A mistake in a regexp is invisible to the byte compiler
;; and to the unit tests until the moment the regexp runs, so the
;; kernel carries a canary of its own for the class: `relint' scans
;; every file of `lib/' for malformed regexps, deprecated syntax and
;; bad practice, and the canary refuses a diagnostic.
;;
;; The linter is development-only infrastructure (docs/ENGINEERING.md
;; §1): the check resolves `relint' in the directories named by
;; YEAH_ELINT_PATH, in the `.dev-elpa' directory of the checkout and in
;; the ELPA directory of the user, and answers 2 (blocked) when the
;; linter is absent -- an absent linter is tooling, not a pass.
;;
;; A checker that dies in the middle answers green to a script that
;; only counts its output (ELISP_BEST_PRACTICES.md §11.21), so every
;; file is wrapped in a `condition-case' and a dead checker is reported
;; as CHECKER FAILED -- its own failure, never a zero.
;;
;; Exit codes: 0 -- every regexp of lib/ passes relint;
;; 1 -- a diagnostic was reported or the checker died;
;; 2 -- the tooling is missing.

;;; Code:

(defun yeah-check--elint-dirs ()
  "Return the directories that may hold the ELPA packages of the checks."
  (let ((dirs nil)
        ;; The runner of the method runs a check in a copy whose HOME is
    ;; the copy, so the ELPA directory of the user is found through
    ;; the home of the real user of the passwd, the way the canary of
    ;; the stands finds the stands.
        (real-home (yeah-check--real-home)))
    (dolist (entry (split-string (or (getenv "YEAH_ELINT_PATH") "") ":" t))
      (push (expand-file-name entry) dirs))
    (push (expand-file-name ".dev-elpa" default-directory) dirs)
    (when real-home
      (push (expand-file-name "elpa" (expand-file-name ".emacs.d" real-home)) dirs))
    (push (expand-file-name "elpa" user-emacs-directory) dirs)
    (nreverse dirs)))

(defun yeah-check--real-home ()
  "Return the home directory of the real user of this process."
  (let ((uid (number-to-string (user-real-uid)))
        (home nil))
    (with-temp-buffer
      (ignore-errors (insert-file-contents "/etc/passwd"))
      (goto-char (point-min))
      (when (re-search-forward
             (concat "^[^:]*:[^:]*:" (regexp-quote uid)
                     ":[^:]*:[^:]*:\\([^:\n]+\\)")
             nil t)
        (setq home (match-string 1))))
    home))

(let ((files (directory-files "lib" t "^[a-z][a-z-]*\\.el\\'"))
      (failures nil)
      (dirs (yeah-check--elint-dirs)))
  (dolist (dir dirs)
    (when (file-directory-p dir)
      (add-to-list 'load-path dir)
      (dolist (sub (directory-files dir t "\\`\\(relint\\|xr\\|package-lint\\)-"))
        (when (file-directory-p sub)
          (add-to-list 'load-path sub)))))
  (condition-case err
      (require 'relint)
    (error
     (message "relint: blocked: relint is not on the load path: %s"
              (error-message-string err))
     (message "relint: run ./scripts/elint-install, or name a directory of ELPA packages with YEAH_ELINT_PATH")
     (kill-emacs 2)))
  (dolist (file files)
    (condition-case err
        (let* ((buf (find-file-noselect file))
               (diags (relint-buffer buf)))
          (dolist (diag diags)
            (let* ((beg (relint-diag-beg-pos diag))
                   (line (with-current-buffer buf
                           (line-number-at-pos beg)))
                   (severity (symbol-name (relint-diag-severity diag))))
              (push (format "%s:%d: %s: %s"
                            (file-name-nondirectory file) line severity
                            (relint-diag-message diag))
                    failures)))
          (kill-buffer buf))
      (error
       (push (format "%s: CHECKER FAILED: %s"
                     (file-name-nondirectory file)
                     (error-message-string err))
             failures))))
  (setq failures (nreverse failures))
  (message "relint: %d files, %d diagnostics" (length files) (length failures))
  (dolist (failure failures)
    (message "relint: %s" failure))
  (kill-emacs (if failures 1 0)))

;;; check-lib-passes-relint.el ends here
