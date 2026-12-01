;;; measure-report.el --- the outcome of a measured run out of its journal -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The instrument of the study (bench/measure-a-study.el) runs one question
;; against a real provider and writes the cost of the run down as JSON.  The
;; outcome is a projection of the journal of the run, and the projection
;; lives here, so that a check can hold it against records it made up: the
;; instrument needs a provider to run, and the projection of its journal
;; needs nothing but the records.
;;
;; Two numbers of the outcome are newer than the rest, and both exist
;; because of the live run of 2026-12-01.  The mixture of the tools says
;; how the run worked: a study that walks a repository with the shell when
;; the digest of the project answers in one call is a study that says so in
;; its own outcome.  And the refusal of the budget of the calls says what
;; the run did when its budget was spent: a run that swallowed the calls of
;; the model (the defect the wave 147 repaired) left no refusal in the
;; journal at all, and an instrument that cannot say so cannot compare the
;; code before the wave with the code after it.

;;; Code:

(require 'cl-lib)

(defun measure-report--number (records type)
  "Return how many records of TYPE the RECORDS hold."
  (length (cl-remove-if-not (lambda (record)
                              (equal type (plist-get record :type)))
                            records)))

(defun measure-report--sum (records type field)
  "Return the sum of FIELD over the records of TYPE in RECORDS."
  (let ((sum 0))
    (dolist (record records)
      (when (equal type (plist-get record :type))
        (let ((value (plist-get record field)))
          (when (numberp value)
            (setq sum (+ sum value))))))
    sum))

(defun measure-report--tools (records)
  "Return the counts of the tools that ran in RECORDS.
The mixture of the tools is the mixture of the run.  A call the run
refused did not run, and the record of it says so: it is counted as a
refusal and not as the work of the tool."
  (let ((counts (make-hash-table :test #'equal)))
    (dolist (record records)
      (when (and (equal "tool-end" (plist-get record :type))
                 (not (eq (plist-get record :ok) :false)))
        (let ((name (or (plist-get record :tool) "unknown")))
          (puthash name (1+ (gethash name counts 0)) counts))))
    (let ((tools nil))
      (maphash (lambda (name count)
                 (setq tools (plist-put tools (intern name) count)))
               counts)
      tools)))

(defun measure-report--refusals (records)
  "Return the refusals of RECORDS: how many, and was one the model's read.
A refusal that the journal holds but no model read is the silence the
wave 147 repaired: the refusal must be the result of the call the model
made, and the instrument says whether the journal carries that result."
  (let ((count 0) (shown nil))
    (dolist (record records)
      (when (and (equal "tool-end" (plist-get record :type))
                 (eq (plist-get record :ok) :false))
        (setq count (1+ count))
        (when (string-match-p "The call was refused"
                              (or (plist-get record :payload) ""))
          (setq shown t))))
    (list count shown)))

(defun measure-report--answer (records)
  "Return the summary the run of RECORDS finished with, or nil."
  (let ((record (cl-find-if
                 (lambda (candidate)
                   (equal "finish" (plist-get candidate :type)))
                 records)))
    (when record
      (plist-get record :summary))))

(defun measure-report--outcome (prompt root model journal started state done
                                      records)
  "Return the outcome of the run the RECORDS describe.
PROMPT, ROOT and MODEL name what was measured, JOURNAL is the path of the
journal of the run, STARTED is when it began, and STATE and DONE say how
it ended."
  (let* ((refusals (measure-report--refusals records))
         (answer (measure-report--answer records)))
    (list :prompt prompt
          :root root
          :model model
          :wall-seconds (- (float-time) started)
          :state state
          :done done
          :tool-calls (measure-report--number records "tool-request")
          :tool-ends (measure-report--number records "tool-end")
          :tools (measure-report--tools records)
          :budget-refusals (nth 0 refusals)
          :refusal-shown (nth 1 refusals)
          :requests (measure-report--number records "usage")
          :compactions (measure-report--number records "compaction")
          :nudges (measure-report--number records "nudge")
          :input-tokens (measure-report--sum records "usage" :input)
          :output-tokens (measure-report--sum records "usage" :output)
          :answer-chars (length (or answer ""))
          :journal journal
          :answer answer)))

(provide 'measure-report)
;;; measure-report.el ends here
