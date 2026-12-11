;;; check-package-lint.el --- the package metadata of lib follows the rules -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; DORMANT until the packaging wave (docs/PLAN.md §17.1).  The kernel
;; does not carry the headers of a package yet, and package-lint is
;; distributed by MELPA, not by GNU ELPA, so this check is not bound to
;; a claim and is not part of the map.  The wave that introduces the
;; headers of the package adds the claim with a control, wires
;; `scripts/elint-install' to the MELPA archive and lets this check
;; answer for the metadata of the package.
;;
;; The check resolves `package-lint' in the directories named by
;; YEAH_ELINT_PATH, in the `.dev-elpa' directory of the checkout and in
;; the ELPA directory of the user, and answers 2 (blocked) when the
;; linter is absent -- an absent linter is tooling, not a pass.  A dead
;; checker reports CHECKER FAILED (ELISP_BEST_PRACTICES.md §11.21).
;;
;; Exit codes: 0 -- package-lint refuses no diagnostic of lib/;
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
      (require 'package-lint)
    (error
     (message "package-lint: blocked: package-lint is not on the load path: %s"
              (error-message-string err))
     (message "package-lint: the packaging wave installs it from MELPA; see docs/PLAN.md §17.1")
     (kill-emacs 2)))
  (setq package-lint-main-file "lib/yeah.el")
  (dolist (file files)
    (condition-case err
        (let* ((buf (find-file-noselect file))
               (diags (package-lint-buffer buf)))
          (dolist (diag diags)
            (push (format "%s:%s: %s %s"
                          (file-name-nondirectory file)
                          (nth 0 diag) (nth 1 diag) (nth 2 diag))
                  failures))
          (kill-buffer buf))
      (error
       (push (format "%s: CHECKER FAILED: %s"
                     (file-name-nondirectory file)
                     (error-message-string err))
             failures))))
  (setq failures (nreverse failures))
  (message "package-lint: %d files, %d diagnostics" (length files) (length failures))
  (dolist (failure failures)
    (message "package-lint: %s" failure))
  (kill-emacs (if failures 1 0)))

;;; check-package-lint.el ends here
