;;; check-a-replaced-block-carries-its-text.el --- the entry is the buffer -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; A growing answer is a replaced block: the replace deletes the old
;; text, inserts the new, and the rendered entry must carry the text
;; the buffer holds now -- the copy road and every reader of the
;; entry read the entry, and a stale text answered for a row that was
;; not on the screen (the fold of 2026-12-31).
;;
;; Exit codes: 0 -- the entry is the buffer's text; 1 -- it went stale.

;;; Code:

(require 'cl-lib)
(require 'yeah-journal)
(require 'yeah-ui)

(defvar yeah-check-replace--failures nil)
(defvar yeah-check-replace--journal nil)
(defvar yeah-check-replace--buffer nil)

(defun yeah-check-replace--note (ok what)
  (unless ok
    (setq yeah-check-replace--failures (cons what yeah-check-replace--failures))
    (message "FAIL %s" what)))

(defun yeah-check-replace--view (answer)
  "Return a view whose Yeah answers ANSWER."
  (yeah-ui-view
   (list (list :type "user-message" :id 1 :payload "go")
         (list :type "assistant-message" :id 2 :payload answer))))

(defun yeah-check-replace--run ()
  "Replace a block and hold the entry to the buffer's text."
  (setq yeah-check-replace--buffer (get-buffer-create "*Yeah check replace*")
        yeah-check-replace--journal (yeah-journal--make
                                     :buffer yeah-check-replace--buffer
                                     :driver nil))
  (with-current-buffer yeah-check-replace--buffer
    (yeah-journal-mode)
    (let ((inhibit-read-only t))
      (erase-buffer))
    (setq yeah-journal--current yeah-check-replace--journal)
    (yeah-journal-full-render yeah-check-replace--journal
                              (yeah-check-replace--view "first words"))
    ;; The answer grows: the projection replaces the block.
    (yeah-journal-update yeah-check-replace--journal
                         (yeah-check-replace--view "first words and a long continuation that arrived after"))
    (yeah-journal--flush-pending yeah-check-replace--journal)
    (let ((entry (catch 'found
                   (maphash (lambda (id e)
                              (when (and (stringp (nth 0 e))
                                         (string-match-p "Yeah" (nth 0 e)))
                                (throw 'found (cons id e))))
                            (yeah-journal-blocks yeah-check-replace--journal))
                   nil))
          (text (with-current-buffer yeah-check-replace--buffer
                  (buffer-substring-no-properties (point-min) (point-max)))))
      (yeah-check-replace--note
       (consp entry) "no rendered entry names the answer")
      (when (consp entry)
        (let ((entry-text (nth 0 (cdr entry))))
          (yeah-check-replace--note
           (and (stringp entry-text)
                (string-match-p "long continuation" entry-text))
           "the rendered entry carries the stale text of the first render")
          (yeah-check-replace--note
           (string-match-p "long continuation" text)
           "the buffer itself lost the continuation"))))))

(defun yeah-check-replace--run-and-report ()
  "Run the replace and answer the verdict."
  (yeah-check-replace--run)
  (when (buffer-live-p yeah-check-replace--buffer)
    (kill-buffer yeah-check-replace--buffer))
  (if yeah-check-replace--failures
      (progn
        (dolist (failure (nreverse yeah-check-replace--failures))
          (message "replaced block FAIL: %s" failure))
        (kill-emacs 1))
    (message "replaced block: the entry is the text the buffer holds")
    (kill-emacs 0)))

;;; check-a-replaced-block-carries-its-text.el ends here
(yeah-check-replace--run-and-report)

