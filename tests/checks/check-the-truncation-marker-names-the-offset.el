;;; check-the-truncation-marker-names-the-offset.el --- the read names the way back -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The live session of 2026-12-09 read its files blind: 27 of 48 reads
;; ended in a marker that said truncated and said nothing about the
;; offset that continues the file, and the model guessed -- GOALS-2026
;; -11.md was read three times, at offsets 1, 80 and 200, before it
;; held what one read at the right offset holds.  The marker now names
;; the offset that continues the file and the total lines of it.
;;
;; Checked here, on a file of 41 lines read at offset 1 limit 10:
;;
;; 1. The model text of the truncated read names "continue with
;;    offset 11 of 41 total lines".
;; 2. A read that reaches the end of the file names no continuation.
;;
;; Exit codes: 0 -- the marker leads; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-files)
(require 'yeah-result)

(let* ((root (make-temp-file "yeah-offset-" t))
       (path (expand-file-name "many-lines.txt" root))
       (failures nil))
  (with-temp-buffer
    (insert "\n")
    (dotimes (_ 40)
      (insert "line\n"))
    (write-region (point-min) (point-max) path))
  (let* ((spec (cl-find "read" (yeah-files-tools)
                        :key (lambda (candidate)
                               (plist-get candidate :name))
                        :test #'string=))
         (handler (plist-get spec :handler))
         (truncated (funcall handler path 1 10))
         (text (yeah-result-model-text truncated)))
    (unless (string-match-p "Continue with offset 11 of 41 total lines\\."
                            text)
      (push (format "the truncated read does not name the continuation: %S"
                    (and (string-match-p "Output truncated" text) t))
            failures))
    (let* ((complete (funcall handler path 30 100))
           (complete-text (yeah-result-model-text complete)))
      (when (plist-get complete :truncated)
        (push "a read of the whole file is marked truncated" failures))
      (when (string-match-p "Continue with offset" complete-text)
        (push "a complete read names a continuation it does not need"
              failures))))
  (delete-directory root t)
  (dolist (failure failures)
    (message "truncation-offset: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-truncation-marker-names-the-offset.el ends here
