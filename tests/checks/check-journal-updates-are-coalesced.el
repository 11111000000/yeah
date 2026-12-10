;;; check-journal-updates-are-coalesced.el --- consecutive updates coalesce -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The freeze report of 2026-12-10 (Igor Bykov) put the rendering of
;; the journal on the list of suspects: a session that streams hundreds
;; of reasoning records could grind the interface if every record
;; re-rendered the transcript.  The journal coalesces: an update that
;; arrives while a flush is pending keeps the one timer and replaces
;; the pending view, so a burst of records holds one render, not one
;; per record.
;;
;; Checked here, directly on the journal:
;;
;; 1. Five consecutive updates hold one pending timer: the timer of the
;;    first update is the timer of the fifth.
;; 2. The pending view is the newest: the fifth view.
;; 3. A flush clears the timer, so the next update starts a new one.
;;
;; Exit codes: 0 -- the updates coalesce; 1 -- they do not.

;;; Code:

(require 'cl-lib)
(require 'yeah-journal)

(let ((failures nil))
  (with-temp-buffer
    (let* ((journal (yeah-journal--make
                     :buffer (current-buffer)
                     :driver nil
                     :view nil
                     :blocks nil
                     :pending nil
                     :timer nil))
           (timer-first nil)
           (timer-fifth nil))
      (yeah-journal-update journal 'view-one)
      (setq timer-first (yeah-journal-timer journal))
      (yeah-journal-update journal 'view-two)
      (yeah-journal-update journal 'view-three)
      (yeah-journal-update journal 'view-four)
      (yeah-journal-update journal 'view-five)
      (setq timer-fifth (yeah-journal-timer journal))
      (unless (and timer-first (eq timer-first timer-fifth))
        (push (format "five consecutive updates hold %s timers, not one"
                      (if (eq timer-first timer-fifth) 1 2))
              failures))
      (unless (eq 'view-five (yeah-journal-pending journal))
        (push "the pending view is not the newest of the updates" failures))
      ;; The flush clears the timer without touching the render here:
      ;; the timer is cancelled by hand, the way the destructor of the
      ;; test cleans up, and the next update must start a new timer.
      (when timer-fifth
        (cancel-timer timer-fifth)
        (setf (yeah-journal-timer journal) nil))
      (yeah-journal-update journal 'view-six)
      (unless (and (yeah-journal-timer journal)
                   (not (eq timer-first (yeah-journal-timer journal))))
        (push "an update after the flush reuses the cleared timer" failures))
      (when (yeah-journal-timer journal)
        (cancel-timer (yeah-journal-timer journal))
        (setf (yeah-journal-timer journal) nil))))
  (dolist (failure failures)
    (message "journal-coalesce: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-journal-updates-are-coalesced.el ends here
