;;; check-a-read-of-a-large-file-is-a-window.el --- a read of a large file is a window -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The live report of 2026-12-10 (Igor Bykov, before the waves of that
;; day): an interactive session that read work log files froze Emacs
;; completely -- keyboard and mouse dead.  The read tool inserted the
;; whole file into memory and counted all of its lines in the one
;; thread the interface has; a work log of hundreds of megabytes is
;; minutes of frozen interface.
;;
;; Since wave i55 a read of a file larger than
;; `yeah-files-read-max-bytes' is a window of its first bytes, cut at a
;; whole line: the insert is bounded, the window says what it is, and
;; it carries no version token -- a token guards an edit only when it
;; speaks for the whole file.
;;
;; Three things are checked here.
;;
;; 1. A file past the bound is read as a window: the metadata names the
;;    window, the note the model reads names it, and no version token
;;    travels with it.
;; 2. A file under the bound is read whole: the version token travels,
;;    and the read behaves as it did.
;; 3. The window keeps whole lines: the content ends at a newline.
;;
;; Exit codes: 0 -- the window holds; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-files)
(require 'yeah-result)

(defun yeah-check--write-lines (path count)
  "Write COUNT numbered lines to PATH and return PATH."
  (with-temp-buffer
    (dotimes (i count)
      (insert (format "line-%03d abcdefghij\n" (1+ i))))
    (write-region (point-min) (point-max) path nil 'silent))
  path)

(let ((failures nil))
  ;; A file past the bound: the window.
  (let* ((root (make-temp-file "yeah-read-window" t))
         (big (yeah-check--write-lines
               (expand-file-name "big.log" root) 100))
         (result nil)
         (metadata nil))
    (let ((yeah-files-read-max-bytes 500))
      (condition-case err
          (setq result (yeah-files--read big)
                metadata (plist-get result :metadata))
        (error
         (push (format "the read of a file past the bound crashed: %S"
                       (cdr err))
               failures))))
    (when (and result (not (eq t (plist-get result :ok))))
      (push "the read of a file past the bound failed" failures))
    (unless (and metadata (eq t (plist-get metadata :windowed)))
      (push "the metadata does not name the read as windowed" failures))
    (unless (and metadata (not (plist-get metadata :version)))
      (push "the windowed read still carries a version token" failures))
    (unless (and metadata
                 (stringp (plist-get metadata :note))
                 (string-match-p "windowed read"
                                 (plist-get metadata :note)))
      (push "the note the model reads does not name the window" failures))
    (unless (and (stringp (plist-get result :content))
                 (string-match-p "line-" (plist-get result :content)))
      (push "the windowed read returned no lines" failures))
    (unless (and (stringp (plist-get result :content))
                 (or (string-suffix-p "\n" (plist-get result :content))
                     (string-empty-p (plist-get result :content))))
      (push "the windowed read ends in the middle of a line" failures))
    (ignore-errors (delete-directory root t)))
  ;; A file under the bound: the whole read, the version token.
  (let* ((root (make-temp-file "yeah-read-whole" t))
         (small (yeah-check--write-lines
                 (expand-file-name "small.log" root) 10))
         (result nil)
         (metadata nil))
    (let ((yeah-files-read-max-bytes 50000))
      (condition-case err
          (setq result (yeah-files--read small)
                metadata (plist-get result :metadata))
        (error
         (push (format "the read of a file under the bound crashed: %S"
                       (cdr err))
               failures))))
    (when (and result (not (eq t (plist-get result :ok))))
      (push "the read of a file under the bound failed" failures))
    (unless (and metadata (not (plist-get metadata :windowed)))
      (push "the read of a file under the bound is marked windowed" failures))
    (unless (and metadata
                 (stringp (plist-get metadata :version))
                 (not (string-empty-p (plist-get metadata :version))))
      (push "the whole read carries no version token" failures))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "read-window: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-read-of-a-large-file-is-a-window.el ends here
