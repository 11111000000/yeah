;;; check-buffer-read-windows-a-large-buffer.el --- the read of a live buffer is bounded -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The live report of 2026-12-11 (Igor Bykov): an interactive session
;; of the attached placement froze while it read a half-megabyte diff.
;; The `read' tool has carried a window since wave i55, but its sibling
;; `buffer-read' had no byte bound at all -- a limit of lines bounds
;; nothing when the lines themselves hold the megabytes, and the live
;; buffers of the editor are exactly where the big texts live.
;;
;; Since this wave a buffer-read of a buffer larger than
;; `yeah-emacs-buffer-read-max-bytes' is a window of its first bytes,
;; cut at a whole line; the metadata names the window; a line that is
;; itself longer than the window is answered by its first bytes -- the
;; bound beats the aesthetics of a whole line.
;;
;; Three things are checked here.
;;
;; 1. A buffer past the bound is read as a window: the metadata names
;;    it, the note the model reads names it, and the content is
;;    bounded.
;; 2. A buffer under the bound is read whole: the read behaves as it
;;    did.
;; 3. The window keeps whole lines, and a line longer than the window
;;    is still answered by its first bytes.
;;
;; Exit codes: 0 -- the window holds; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-emacs)
(require 'yeah-result)

(let ((failures nil))
  ;; A buffer past the bound: the window.
  (with-temp-buffer
    (rename-buffer "yeah-check-windowed" t)
    (insert (make-string 100 ?a) "\n"
            (make-string 100 ?b) "\n"
            (make-string 100 ?c) "\n")
    (let* ((yeah-emacs-buffer-read-max-bytes 120)
           (result (yeah-emacs-buffer-read (buffer-name)))
           (metadata (plist-get result :metadata)))
      (unless (eq t (plist-get result :ok))
        (push "the read of a buffer past the bound failed" failures))
      (unless (and metadata (eq t (plist-get metadata :windowed)))
        (push "the metadata does not name the buffer-read as windowed"
              failures))
      (unless (and metadata
                   (stringp (plist-get metadata :note))
                   (string-match-p "windowed buffer read"
                                   (plist-get metadata :note)))
        (push "the note the model reads does not name the window"
              failures))
      (unless (eq t (plist-get result :truncated))
        (push "the windowed buffer-read does not say it is truncated"
              failures))
      (unless (and (stringp (plist-get result :content))
                   (<= (length (plist-get result :content))
                       yeah-emacs-buffer-read-max-bytes)
                   (> (length (plist-get result :content)) 0))
        (push "the windowed buffer-read is not bounded" failures))
      (unless (string-suffix-p "\n" (plist-get result :content))
        (push "the windowed buffer-read ends in the middle of a line"
              failures))))
  ;; A buffer under the bound: the whole read.
  (with-temp-buffer
    (rename-buffer "yeah-check-whole" t)
    (insert "one\ntwo\nthree\n")
    (let* ((result (yeah-emacs-buffer-read (buffer-name)))
           (metadata (plist-get result :metadata)))
      (unless (eq t (plist-get result :ok))
        (push "the read of a buffer under the bound failed" failures))
      (unless (and metadata (not (plist-get metadata :windowed)))
        (push "the read of a buffer under the bound is marked windowed"
              failures))
      (unless (equal "one\ntwo\nthree\n" (plist-get result :content))
        (push "the read of a buffer under the bound changed its answer"
              failures))))
  ;; A line longer than the window: the bound still answers.
  (with-temp-buffer
    (rename-buffer "yeah-check-oneline" t)
    (insert (make-string 300000 ?x))
    (let* ((yeah-emacs-buffer-read-max-bytes 1000)
           (result (yeah-emacs-buffer-read (buffer-name)))
           (metadata (plist-get result :metadata)))
      (unless (eq t (plist-get result :ok))
        (push "the read of a line past the bound failed" failures))
      (unless (and (eq t (plist-get metadata :windowed))
                   (= (length (plist-get result :content)) 1000))
        (push "the line past the bound is not answered by its first bytes"
              failures))))
  (dolist (failure failures)
    (message "buffer-read-window: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-buffer-read-windows-a-large-buffer.el ends here
