;;; check-a-journal-pulse-rides-the-transcript-end.el --- the pulse at the end -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The request of 2026-12-31: the live indicator of a run spun in the
;; mode line alone.  The pulse now also rides the row the journal
;; writes to: an overlay at the end of the transcript carries the
;; frame and the elapsed time, moves to the new end with every
;; application, turns with the tick, and is gone when the run stops.
;;
;; Exit codes: 0 -- the row spins while the run works and leaves when
;; it stops; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-journal)
(require 'yeah-ui)

(defvar yeah-check-pulse--failures nil)
(defvar yeah-check-pulse--journal nil)
(defvar yeah-check-pulse--buffer nil)

(defun yeah-check-pulse--note (ok what)
  (unless ok
    (setq yeah-check-pulse--failures (cons what yeah-check-pulse--failures))
    (message "FAIL %s" what)))

(defun yeah-check-pulse--view (running)
  "Return a view of one call; RUNNING leaves the call unmatched.
A call no end answers is a run still working; a turn that ends is a
run that stopped."
  (yeah-ui-view
   (append
    (list (list :type "user-message" :id 1 :payload "go")
          (list :type "tool-request" :id 2 :tool "bash"
                :args "(\"ls\")" :tool_call_id "call-1"))
    (unless running
      (list (list :type "tool-end" :id 3 :tool "bash" :ok t
                  :payload "file1" :tool_call_id "call-1")
            (list :type "turn-end" :id 4 :state "completed"))))))

(defun yeah-check-pulse--open ()
  "Open a journal of a finished call."
  (setq yeah-check-pulse--buffer (get-buffer-create "*Yeah check pulse*")
        yeah-check-pulse--journal (yeah-journal--make
                                   :buffer yeah-check-pulse--buffer
                                   :driver nil))
  (with-current-buffer yeah-check-pulse--buffer
    (yeah-journal-mode)
    (let ((inhibit-read-only t))
      (erase-buffer))
    (setq yeah-journal--current yeah-check-pulse--journal)
    (yeah-journal-full-render yeah-check-pulse--journal
                              (yeah-check-pulse--view nil))))

(defun yeah-check-pulse--run ()
  "Hold the live row to its law."
  (cl-letf (((symbol-value 'noninteractive) nil))
    (with-current-buffer yeah-check-pulse--buffer
      (yeah-journal-update yeah-check-pulse--journal (yeah-check-pulse--view t))
      (yeah-journal--flush-pending yeah-check-pulse--journal))
    (let ((row (with-current-buffer yeah-check-pulse--buffer
                 yeah-journal--spinner-row)))
      (yeah-check-pulse--note
       (overlayp row) "the live run carries no overlay row")
      (when (overlayp row)
        (let ((string (overlay-get row 'after-string)))
          (yeah-check-pulse--note
           (and (stringp string)
                (not (string-empty-p string))
                (string-match-p "[⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏/\\\\|]" string))
           (format "the overlay row carries no live frame: %S" string)))
        (yeah-check-pulse--note
         (= (overlay-start row)
            (with-current-buffer yeah-check-pulse--buffer (1- (point-max))))
         "the overlay row does not stand at the end of the transcript")
        ;; A tick turns the frame; an append moves the row to the new
        ;; end; the stop takes the row away.
        (let ((before (overlay-get row 'after-string)))
          (with-current-buffer yeah-check-pulse--buffer
            (yeah-journal--spinner-tick yeah-check-pulse--journal))
          (let ((after (overlay-get row 'after-string)))
            (yeah-check-pulse--note
             (and (stringp after) (not (equal before after)))
             (format "the tick did not turn the row: %S -> %S" before after))))
        (with-current-buffer yeah-check-pulse--buffer
          (let ((inhibit-read-only t))
            (goto-char (point-max))
            (insert "appended by the run\n"))
          (yeah-journal--spinner-row-sync)
          (yeah-check-pulse--note
           (= (overlay-start row) (1- (point-max)))
           "the row did not follow the growth of the journal"))
        (with-current-buffer yeah-check-pulse--buffer
          (yeah-journal-update yeah-check-pulse--journal
                               (yeah-check-pulse--view nil))
          (yeah-journal--flush-pending yeah-check-pulse--journal))
        (yeah-check-pulse--note
         (not (overlayp (with-current-buffer yeah-check-pulse--buffer
                          yeah-journal--spinner-row)))
         "the stopped run left its row behind")))))

(defun yeah-check-pulse--run-and-report ()
  "Open the journal, run the law, and answer the verdict."
  (yeah-check-pulse--open)
  (yeah-check-pulse--run)
  (when (buffer-live-p yeah-check-pulse--buffer)
    (kill-buffer yeah-check-pulse--buffer))
  (if yeah-check-pulse--failures
      (progn
        (dolist (failure (nreverse yeah-check-pulse--failures))
          (message "pulse row FAIL: %s" failure))
        (kill-emacs 1))
    (message "pulse row: the pulse rides the last row while the run works")
    (kill-emacs 0)))

;;; check-a-journal-pulse-rides-the-transcript-end.el ends here
(yeah-check-pulse--run-and-report)

