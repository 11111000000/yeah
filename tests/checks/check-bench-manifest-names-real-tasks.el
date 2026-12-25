;;; check-bench-manifest-names-real-tasks.el --- the manifest names real tasks -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The manifest of the parity benchmark is the single place the runner
;; reads the task set from.  Nothing else held it honest before the
;; claim `the-bench-manifest-names-real-tasks': a :directory entry of
;; `yeah-bench-manifest' could name a directory that does not exist
;; under bench/tasks, or a directory whose check.sh is gone or not
;; executable, and the claim of the manifest -- "parity-set-v3 names
;; only real tasks" -- would hold nothing about it.  The map named
;; bench/manifest.el uncovered (docs/PLAN.md §18, sequence T1), and
;; this check closes it: every :directory the manifest names exists,
;; carries an executable check.sh, and that check.sh is the command
;; the entry's :check names (`bash ./check.sh', resolved against the
;; directory of the task, exactly the resolution bench/run-bench.el
;; documents).
;;
;; Since wave i250 the check also holds every entry to a :category of the
;; closed list `yeah-bench-categories' and the file to the id of its set
;; (`yeah-bench-set-id'): the page of the benchmark draws a chart by
;; category and labels every run by its set.
;;
;; The negative control bites at the subject itself: renaming a
;; :directory in bench/manifest.el to a path that does not exist makes
;; this check answer 1, so a manifest that names a phantom task cannot
;; keep the claim.  A :category taken out of an entry answers 1 the same
;; way.
;;
;; Exit codes: 0 -- every entry names a real task with a check and a
;; category; 1 -- one does not.

;;; Code:

(require 'cl-lib)

(defvar yeah-check--check-dir
  (file-name-as-directory
   (expand-file-name
    (file-name-directory (or load-file-name buffer-file-name default-directory))))
  "The directory that holds this check.")

(defvar yeah-check--root
  (file-name-as-directory (expand-file-name "../.." yeah-check--check-dir))
  "The root of the repository.")

(defvar yeah-check--runner
  (expand-file-name "bench/run-bench.el" yeah-check--root)
  "The file of the runner of the benchmark.")

(load yeah-check--runner nil 'nomessage)

;; The runner resolves its own root from the place it was loaded from;
;; the load above named it, so `yeah-bench--root' now answers for this
;; checkout.  The manifest is loaded from the same root the runner
;; reads tasks from: one set, one place.
(load (expand-file-name "bench/manifest.el" (yeah-bench--root)) nil 'nomessage)

(let ((failures nil))
  (let ((entries (cl-remove-if-not
                  (lambda (entry) (plist-get entry :directory))
                  yeah-bench-manifest)))
    (when (null entries)
      (push "the manifest holds no entry with a :directory" failures))
    (dolist (entry entries)
      (let* ((id (plist-get entry :id))
             (dir-name (plist-get entry :directory))
             (check (plist-get entry :check))
             (dir (expand-file-name dir-name yeah-check--root))
             (check-sh (expand-file-name "check.sh" dir)))
        (unless (and (file-directory-p dir)
                     ;; Under the root, and specifically under
                     ;; bench/tasks/: the manifest of the benchmark
                     ;; names tasks, not places outside the set.
                     (string-prefix-p
                      (expand-file-name "bench/tasks" yeah-check--root)
                      dir))
          (push (format "%s: :directory %S does not exist under bench/tasks"
                        id dir-name)
                failures))
        (unless check
          (push (format "%s: the entry names no :check" id) failures))
        ;; The runner resolves the :check by words: a word that
        ;; starts with `./' is expanded against the directory of the
        ;; task (bench/run-bench.el, `yeah-bench--check-command').
        ;; The file such a word names must be the check.sh of that
        ;; directory: a :check that names anything else runs a judge
        ;; the task does not carry.
        (when check
          (let* ((words (split-string check))
                 (task-words (cl-remove-if-not
                              (lambda (word)
                                (string-prefix-p "./" word))
                              words))
                 (named (and task-words
                             (expand-file-name (car task-words) dir))))
            (unless (and named (file-equal-p named check-sh))
              (push (format "%s: :check %S does not name check.sh of %S"
                            id check dir-name)
                    failures)))
          (unless (file-exists-p check-sh)
            (push (format "%s: :check %S names no check.sh in %S"
                          id check dir-name)
                  failures))
          (when (file-exists-p check-sh)
            (unless (file-executable-p check-sh)
              (push (format "%s: check.sh in %S is not executable"
                            id dir-name)
                    failures)))))))
  ;; Every entry carries a category of the closed list, an id of its own,
  ;; and the file names the set (wave i250): the page of the benchmark
  ;; draws a chart by category and labels every run by its set, and a
  ;; task without a category is a column no chart can place.
  (dolist (entry yeah-bench-manifest)
    (unless (member (plist-get entry :category) yeah-bench-categories)
      (push (format "%s: :category %S is not one of %S"
                    (plist-get entry :id)
                    (plist-get entry :category)
                    yeah-bench-categories)
            failures)))
  (unless (and (stringp yeah-bench-set-id)
               (string-match-p "\\`parity-set-v[0-9]+\\'" yeah-bench-set-id))
    (push (format "the manifest names the set %S" yeah-bench-set-id) failures))
  (let ((ids (mapcar (lambda (entry) (plist-get entry :id)) yeah-bench-manifest)))
    (unless (equal ids (delete-dups (copy-sequence ids)))
      (push "two entries of the manifest share an id" failures)))

  (dolist (failure failures)
    (message "bench-manifest-names-real-tasks: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-bench-manifest-names-real-tasks.el ends here
