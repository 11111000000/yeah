;;; check-the-measure-of-the-context-is-the-window-the-model-sees.el --- canary for the measure -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The report on the window of the context (docs/CONTEXT-WINDOW-REPORT.ru.md,
;; section 4) measured the old measure of the kernel: the estimate summed the
;; folded text of every record of the projection, so the measure grew with
;; the journal of the run and not with the window of the model.  The runs
;; wave41b..wave42-1 crossed the budget of 60 000 tokens after 68-83 calls
;; of the tools, while the last request to the provider carried 1 640-1 713
;; tokens: the bar showed 570 percent of the budget on a window that was
;; three percent full, and the run compacted -- lost detail -- for nothing.
;;
;; The check plays that shape with a journal of four hundred results of
;; tools, the journal long enough that the old measure crosses the budget,
;; and asserts:
;;
;; 1. the estimate of the whole projection still crosses the budget -- the
;;    journal is long enough to have fooled the old measure;
;; 2. the measure of the context stays under a bound of the window: the
;;    window of the model holds 24 000 characters, and the measure counts
;;    that window and not the journal; the report of the provider stays
;;    the floor of the measure;
;; 3. the journal grows and the measure does not cross the budget: a
;;    hundred more results leave the measure inside the same bound;
;; 4. the trigger of the compaction follows the measure: a journal that
;;    long does not overflow the budget, and a report of the provider that
;;    fills the window does.
;;
;; The verdict is decided by construction: the control of the claim puts the
;; sum of the run back into the measure -- the estimate of every record of
;; the projection -- and the check then fails by its own assertion, because
;; the measure crosses the budget the window never crossed.
;;
;; Exit codes: 0 -- the measure is the window the model sees; 1 -- it is not.

;;; Code:

(require 'cl-lib)
(require 'yeah-session)
(require 'yeah-context)

(defconst yeah-check--records 400
  "How many results of tools the journal of the run holds.")

(defconst yeah-check--payload 600
  "How many characters one result of a tool carries.")

(defconst yeah-check--reported 3100
  "What the provider reported for the last request of the run.")

(defconst yeah-check--bound 12000
  "The bound of the measure: the window of 24 000 characters holds about
6 000 tokens, and the bound has room for the fold of the last entry and
for the calibration of the estimate.")

(defun yeah-check--session (extra)
  "Return a session whose journal holds YEAH-CHECK--RECORDS + EXTRA results.
One usage record names what the provider reported for the last request."
  (let* ((root (make-temp-file "yeah-window" t))
         (session (yeah-session-open "window" root)))
    (dotimes (_ (+ yeah-check--records extra))
      (yeah-events-write session "tool-end" :tool "read" :ok t
                         :payload (make-string yeah-check--payload ?x)))
    (yeah-events-write session "usage"
                       :input (- yeah-check--reported 100) :output 100)
    session))

(defun yeah-check--projection (session)
  "Return the projection the measure of SESSION speaks of."
  (yeah-context-project session))

(let* ((session (yeah-check--session 0))
       (records (yeah-check--projection session))
       (usage (yeah-context-usage records))
       (size (yeah-context-size records))
       (failures nil))
  ;; 1. The journal is long enough to have fooled the old measure.
  (unless (> (plist-get usage :estimated) yeah-context-default-budget)
    (push (format "the journal of %d records estimates at %d tokens and does not cross the budget of %d: the shape of the run of the report is not here"
                  (length records) (plist-get usage :estimated)
                  yeah-context-default-budget)
          failures))
  ;; 2. The measure counts the window and not the journal.
  (unless (>= size yeah-check--reported)
    (push (format "the measure is %d and lies under the report of the provider %d: the floor of the measure is gone"
                  size yeah-check--reported)
          failures))
  (unless (< size yeah-check--bound)
    (push (format "the measure is %d and crosses the bound %d of the window: the measure counts the journal and not the window the model sees"
                  size yeah-check--bound)
          failures))
  ;; 3. The journal grows and the window does not.
  (let* ((grown (yeah-check--session 100))
         (grown-size (yeah-context-size (yeah-check--projection grown))))
    (unless (< grown-size yeah-check--bound)
      (push (format "the measure of the grown journal is %d and crosses the bound %d: the journal grew and the window grew with it"
                    grown-size yeah-check--bound)
            failures)))
  ;; 4. The trigger of the compaction follows the measure.
  (when (yeah-context-overflow-p records)
    (push (format "the journal of %d records overflowed the budget of %d at the measure of %d: the run would compact a window that is not full"
                  (length records) yeah-context-default-budget size)
          failures))
  (let* ((full (yeah-check--session 0))
         (full-records nil))
    (yeah-events-write full "usage" :input 60000 :output 1000)
    (setq full-records (yeah-check--projection full))
    (unless (yeah-context-overflow-p full-records)
      (push (format "the report of the provider that fills the window (%d) did not overflow the budget of %d: the floor of the measure does not drive the trigger"
                    (yeah-context-size full-records) yeah-context-default-budget)
            failures)))
  (dolist (failure failures)
    (message "check-the-measure-of-the-context-is-the-window-the-model-sees: %s" failure))
  (when failures
    (message "check-the-measure-of-the-context-is-the-window-the-model-sees: FAILED")
    (kill-emacs 1))
  (message "check-the-measure-of-the-context-is-the-window-the-model-sees: the measure of %d records is %d tokens, the estimate of the journal is %d, the report of the provider is %d"
           (length records) size
           (plist-get usage :estimated) yeah-check--reported)
  (message "check-the-measure-of-the-context-is-the-window-the-model-sees: passed")
  (kill-emacs 0))

;;; check-the-measure-of-the-context-is-the-window-the-model-sees.el ends here
