;;; check-the-grep-of-a-directory-is-bounded.el --- a directory search is bounded -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The live report of 2026-12-10, from Igor Bykov: a session that
;; analyzed work log files froze Emacs completely.  The grep tool
;; inserted every file below a directory, each one whole, in the one
;; thread the interface has -- and a limit of matches stops nothing
;; when the files hold no matches: a directory of thousands of logs is
;; tens of minutes of frozen interface.
;;
;; Since wave i56 the scan of a directory is bounded by
;; `yeah-files-grep-max-scan-bytes': a search that stops at the bound
;; says where it stopped, so the model knows what was not searched.
;;
;; Three things are checked here.
;;
;; 1. A search past the bound stops: the metadata says so, and the note
;;    the model reads names the bound and the directory.
;; 2. A search under the bound scans every file and says nothing of a
;;    stop.
;; 3. The single-file grep is untouched: it finds its match.
;;
;; Exit codes: 0 -- the bound holds; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-files)

(defun yeah-check--fill (root count)
  "Write COUNT small files without matches below ROOT."
  (dotimes (i count)
    (let ((path (expand-file-name (format "log-%03d.txt" i) root)))
      (with-temp-buffer
        (insert (format "no matches here %d\n" i))
        (write-region (point-min) (point-max) path nil 'silent)))))

(let ((failures nil))
  ;; A search past the bound stops and says so.
  (let* ((root (make-temp-file "yeah-grep-bound" t))
         (result nil)
         (metadata nil))
    (yeah-check--fill root 10)
    (let ((yeah-files-grep-max-scan-bytes 60))
      (condition-case err
          (setq result (yeah-files--grep "nothing-matches-this" root)
                metadata (plist-get result :metadata))
        (error
         (push (format "the bounded grep crashed: %S" (cdr err))
               failures))))
    (unless (and result (eq t (plist-get result :ok)))
      (push "the bounded grep did not answer ok" failures))
    (unless (and metadata (eq t (plist-get metadata :stopped)))
      (push "the metadata does not say the search stopped" failures))
    (unless (and metadata
                 (integerp (plist-get metadata :scanned-files))
                 (< (plist-get metadata :scanned-files) 10))
      (push "the search scanned every file despite the bound" failures))
    (unless (and metadata
                 (stringp (plist-get metadata :note))
                 (string-match-p "scan bound" (plist-get metadata :note)))
      (push "the note the model reads does not name the scan bound" failures))
    (ignore-errors (delete-directory root t)))
  ;; A search under the bound scans every file.
  (let* ((root (make-temp-file "yeah-grep-free" t))
         (result nil)
         (metadata nil))
    (yeah-check--fill root 10)
    (let ((yeah-files-grep-max-scan-bytes 1048576))
      (condition-case err
          (setq result (yeah-files--grep "nothing-matches-this" root)
                metadata (plist-get result :metadata))
        (error
         (push (format "the unbounded grep crashed: %S" (cdr err))
               failures))))
    (unless (and result (eq t (plist-get result :ok)))
      (push "the unbounded grep did not answer ok" failures))
    (unless (and metadata (not (plist-get metadata :stopped)))
      (push "the search under the bound says it stopped" failures))
    (ignore-errors (delete-directory root t)))
  ;; The single-file grep still finds its match.
  (let* ((root (make-temp-file "yeah-grep-one" t))
         (path (expand-file-name "one.log" root))
         (result nil))
    (with-temp-buffer
      (insert "the needle is here\n")
      (write-region (point-min) (point-max) path nil 'silent))
    (condition-case err
        (setq result (yeah-files--grep "needle" path))
      (error
       (push (format "the single-file grep crashed: %S" (cdr err))
             failures)))
    (unless (and result
                 (stringp (plist-get result :content))
                 (string-match-p "needle" (plist-get result :content)))
      (push "the single-file grep lost its match" failures))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "grep-bound: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-grep-of-a-directory-is-bounded.el ends here
