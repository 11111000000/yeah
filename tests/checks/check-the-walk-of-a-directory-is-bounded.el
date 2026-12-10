;;; check-the-walk-of-a-directory-is-bounded.el --- the walk of a tree is bounded -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The walk of a tree is synchronous work in the thread that runs it,
;; and a tree can hold anything: a monorepo or a home directory walks
;; past a hundred thousand files, and the walk alone -- before any
;; file is read -- holds the thread the interface has.  The bounds of
;; grep count the bytes it inserts, not the files it walks; the limit
;; of glob counts the paths it shows, not the files it visited.
;;
;; Since wave i62 the discovery itself stops at
;; `yeah-files-discover-max-files' files, and the tool that asked for
;; it says where the walk stopped.
;;
;; Two things are checked here.
;;
;; 1. A glob of a tree past the bound answers with the note of the
;;    stop.
;; 2. A glob of a tree under the bound carries no note.
;;
;; Exit codes: 0 -- the walk is bounded; 1 -- it is not.

;;; Code:

(require 'cl-lib)
(require 'yeah-files)

(defun yeah-check--fill (root count)
  "Write COUNT small files below ROOT."
  (dotimes (i count)
    (let ((path (expand-file-name (format "file-%03d.txt" i) root)))
      (write-region "x" nil path nil 'silent))))

(let ((failures nil))
  ;; A glob past the bound answers with the note of the stop.
  (let* ((root (make-temp-file "yeah-walk-bound" t))
         (result nil)
         (metadata nil))
    (yeah-check--fill root 30)
    (let ((yeah-files-discover-max-files 10))
      (condition-case err
          (setq result (yeah-files--glob "file-" root)
                metadata (plist-get result :metadata))
        (error
         (push (format "the bounded glob crashed: %S" (cdr err))
               failures))))
    (unless (and result (eq t (plist-get result :ok)))
      (push "the bounded glob did not answer ok" failures))
    (unless (and metadata (eq t (plist-get metadata :stopped)))
      (push "the metadata does not say the walk stopped" failures))
    (unless (and metadata
                 (stringp (plist-get metadata :note))
                 (string-match-p "walk stopped"
                                 (plist-get metadata :note)))
      (push "the note the model reads does not name the stop" failures))
    (ignore-errors (delete-directory root t)))
  ;; A glob under the bound carries no note.
  (let* ((root (make-temp-file "yeah-walk-free" t))
         (result nil))
    (yeah-check--fill root 10)
    (let ((yeah-files-discover-max-files 1000))
      (condition-case err
          (setq result (yeah-files--glob "file-" root))
        (error
         (push (format "the free glob crashed: %S" (cdr err))
               failures))))
    (unless (and result (eq t (plist-get result :ok)))
      (push "the free glob did not answer ok" failures))
    (when (and (plist-get result :metadata)
               (plist-get (plist-get result :metadata) :stopped))
      (push "the glob of a small tree says its walk stopped" failures))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "walk-bound: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-walk-of-a-directory-is-bounded.el ends here
