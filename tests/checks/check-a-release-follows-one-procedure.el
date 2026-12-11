;;; check-a-release-follows-one-procedure.el --- the release is one procedure -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The live session of 2026-12-11 (session-2-18cb68, turn 2) asked for
;; a tag and spent 8 min 45 s on the archaeology of how the last one
;; was cut: the convention lived only in the git history, and the tag
;; was never released.
;;
;; Since wave i78 the release is one procedure: AGENTS.md and
;; ENGINEERING name the steps (clean tree, green gate, the bump of the
;; one source, the commit, the annotated tag, the push), and
;; `scripts/dev release` does the mechanics -- it refuses a dirty tree
;; and a version that does not advance the source, and --dry-run
;; prints the plan without touching anything.
;;
;; Exit codes: 0 -- the procedure holds; 1 -- it does not.

;;; Code:

(require 'cl-lib)

(defun yeah-check--root ()
  "Return the root of the project."
  (expand-file-name default-directory))

(defun yeah-check--text (path)
  "Return the text of PATH, or nil when it cannot be read."
  (when (file-readable-p path)
    (with-temp-buffer
      (insert-file-contents path)
      (buffer-string))))

(defun yeah-check--make-repo (directory)
  "Make a minimal release repository in DIRECTORY.
The repository carries scripts/dev and the four files of the version,
committed, so its tree is clean."
  (make-directory directory t)
  (dolist (file '("scripts/dev" "VERSION" "README.md"
                  "site/index.html" "lib/yeah.el"))
    (let ((source (expand-file-name file (yeah-check--root)))
          (target (expand-file-name file directory)))
      (make-directory (file-name-directory target) t)
      (copy-file source target t)))
  (dolist (command
           '("git init -q"
             "git config user.name check"
             "git config user.email check@example.invalid"
             "git add scripts/dev VERSION README.md site/index.html lib/yeah.el"
             "git commit -qm initial"))
    (call-process "sh" nil nil nil "-c"
                  (format "cd %s && %s"
                          (shell-quote-argument directory) command))))

(defun yeah-check--release (directory &rest args)
  "Run scripts/dev release with ARGS in the repo of DIRECTORY.
Return (STATUS OUTPUT)."
  (with-temp-buffer
    (let ((status
           (call-process
            "sh" nil t nil "-c"
            (format "cd %s && ./scripts/dev release %s"
                    (shell-quote-argument directory)
                    (string-join args " ")))))
      (list status (buffer-string)))))

(let ((failures nil))
  ;; The documents name the procedure.
  (let ((agents (yeah-check--text (expand-file-name "AGENTS.md" (yeah-check--root))))
        (engineering (yeah-check--text
                      (expand-file-name "docs/ENGINEERING.md" (yeah-check--root)))))
    (dolist (pair `((,agents "AGENTS.md") (,engineering "docs/ENGINEERING.md")))
      (let ((text (car pair))
            (name (cadr pair)))
        (unless (and text (string-match-p "The release of a tag" text))
          (push (format "%s names no release of a tag" name) failures))
        (when text
          (let ((start (string-match "The release of a tag" text)))
            (when start
              (let ((section (substring text start
                                         (min (length text)
                                              (+ start 4000)))))
                (dolist (word '("gate-fast" "VERSION" "chore(release)"
                                "annotated" "push"))
                  (unless (string-match-p (regexp-quote word) section)
                    (push (format "%s names no %s of the release" name word)
                          failures))))))))))
  ;; The command answers on a clean tree, a non-advancing version and a
  ;; dirty tree, in a repository of its own.
  (let* ((repo (make-temp-file "yeah-release" t))
         (dry nil)
         (stale nil)
         (dirty nil))
    (yeah-check--make-repo repo)
    (setq dry (apply #'yeah-check--release repo
                     '("0.99.0" "--dry-run")))
    (unless (and (= 0 (car dry))
                 (string-match-p "bump the source" (cadr dry))
                 (string-match-p "chore(release)" (cadr dry))
                 (string-match-p "git push origin main v0.99.0" (cadr dry)))
      (push (format "the dry run does not name the plan: %S" dry) failures))
    (setq stale (apply #'yeah-check--release repo '("0.1.0" "--dry-run")))
    (unless (= 2 (car stale))
      (push (format "a version that does not advance the source was not refused: %S"
                    stale)
            failures))
    (with-temp-buffer
      (let ((path (expand-file-name "VERSION" repo)))
        (insert-file-contents path)
        (goto-char (point-max))
        (insert "\n")
        (write-region (point-min) (point-max) path nil 'silent)))
    (setq dirty (apply #'yeah-check--release repo '("0.99.0" "--dry-run")))
    (unless (and (= 2 (car dirty))
                 (string-match-p "dirty" (cadr dirty)))
      (push (format "a dirty tree was not refused: %S" dirty) failures))
    (ignore-errors (delete-directory repo t)))
  (dolist (failure failures)
    (message "release-procedure: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-release-follows-one-procedure.el ends here.
