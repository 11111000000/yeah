;;; check-a-run-that-spends-its-call-budget-asks-for-its-report.el --- a run that spends its call budget asks for its report -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A run that calls the tools for ever does not finish.  The live run of
;; 2026-12-01 made four hundred and eighty-one calls of the tools for a
;; question that the digest of the project answers in one, and nothing in
;; the kernel stopped it: the budgets of the kernel bound the tokens of the
;; context, the nudges, the refusals and the retries, and not the work of
;; the run.
;;
;; The kernel gives the run a budget of the calls.  When the budget is
;; spent the run asks the model for its report instead of another call, and
;; a model that does not report ends the run as a failed run that says so.
;;
;; Three things are checked here.
;;
;; 1. The run stops calling the tools when the budget is spent: the number
;;    of the calls of the tools does not pass the budget.
;; 2. The run asks for its report: the journal holds the demand.
;; 3. A model that never reports ends the run, and the journal says that
;;    the budget of the calls was the reason.
;;
;; The model here is a FAKE: a transport that calls a tool again and again
;; and never calls the tool that ends the run.  No network is touched and no
;; tool runs.
;;
;; Exit codes: 0 -- the run asked for its report and ended; 1 -- it did not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defconst yeah-check--budget 5
  "The budget of the calls of the run of the check.
The budget is small so that the check is fast; the number is a parameter of
the kernel and not a constant of the check.")

(defconst yeah-check--tool-limit 40
  "How many calls the fake model makes before it stops.
The limit is the safety net of the check: a run that does not end by itself
must not hang the check.")

(defun yeah-check--probe ()
  "Register the tool the fake model calls, and allow it."
  (yeah-tools-reset-for-test)
  (yeah-perm-rules-reset-for-test)
  (yeah-tools-register
   (list :name "probe" :description "probe"
         :input (list (list :name "step" :type 'string))
         :handler (lambda (step) (format "the output of the probe %s" step))))
  (yeah-perm-rules-add (yeah-perm-rule-make "probe" "*" 'allow))
  (yeah-perm-rules-add (yeah-perm-rule-make "finish" "*" 'allow)))

(defun yeah-check--answer (counter callback)
  "Answer the model with another call of the tool, and count the answer.
COUNTER is the cell that holds the number of the answers the model gave.
The answer comes in a tick and not in the stack of the call of the tool: the
answers of the model inside the answers of the model nest deeper than the
Lisp interpreter allows."
  (setcdr counter (1+ (cdr counter)))
  (when (< (cdr counter) yeah-check--tool-limit)
    (funcall callback
             (list 'tool-call
                   ;; Every call of the tool carries its own argument: the
                   ;; harness runs the same call once, and a fake model that
                   ;; repeats one call asks for a drop and not for work.
                   (list (list :name "probe")
                         (list (format "step-%d" (cdr counter)))
                         (lambda (_value)
                           (run-at-time
                            0 nil
                            (lambda ()
                              (yeah-check--answer counter callback)))))))))

(defun yeah-check--transport (counter)
  "Return a transport whose model calls the tool again and again.
COUNTER is the cell that holds the number of the answers the model gave.
The model never calls the tool that ends the run: the run must ask for the
report and must end without one."
  (lambda (_prompt callback)
    (yeah-check--answer counter callback)))

(defun yeah-check--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(defun yeah-check--run ()
  "Run a turn whose model never reports, and return what happened."
  (let* ((root (make-temp-file "yeah-calls" t))
         (session (yeah-session-open "calls" root))
         (counter (cons 0 0))
         (turn nil))
    (yeah-check--probe)
    (setq turn (yeah-turn-run session "do the thing"
                               (yeah-check--transport counter)
                               nil 60000 2 nil nil nil nil nil nil nil
                               yeah-check--budget))
    (let ((deadline (+ (float-time) 20)))
      (while (and (not (yeah-turn-done turn))
                  (< (float-time) deadline))
        (accept-process-output nil 0.02)))
    (let ((result (list :calls (cdr counter)
                         :state (yeah-turn-state turn)
                         :done (yeah-turn-done turn)
                         :error (yeah-turn-error turn)
                         :records (yeah-check--records root "calls"))))
      (unless (yeah-turn-done turn)
        (ignore-errors (yeah-turn-cancel turn "the check is over")))
      (ignore-errors (delete-directory root t t))
      result)))

(defun yeah-check--records-of-type (records type)
  "Return the records of TYPE in RECORDS."
  (cl-remove-if-not (lambda (record)
                      (equal type (plist-get record :type)))
                    records))

(defun yeah-check--tool-ends (records)
  "Return the records of the calls of the tools that ran in RECORDS.
A call that the run refused is not a call of a tool: the tool did not run,
and the record of it says that it failed.  The budget of the calls bounds
the work of the run, and a refusal is the answer that ends the work."
  (cl-remove-if-not (lambda (record)
                      (not (eq (plist-get record :ok) :false)))
                    (yeah-check--records-of-type records "tool-end")))

(defun yeah-check--failures (result)
  "Return the ways in which the run did not ask for its report and end."
  (let* ((records (plist-get result :records))
         (tool-ends (yeah-check--tool-ends records))
         (demands (cl-remove-if-not
                    (lambda (record)
                      (and (equal "nudge" (plist-get record :type))
                           (string-match-p "budget of the calls"
                                           (format "%s" (or (plist-get record :payload) "")))))
                    (yeah-check--records-of-type records "nudge")))
         (unfinished (yeah-check--records-of-type records "unfinished"))
         (failures nil))
    (unless (plist-get result :done)
      (push (format "the run did not end: the model called the tool %d times and the run went on"
                    (plist-get result :calls))
            failures))
    (unless (eq 'failed (plist-get result :state))
      (push (format "the run ended in %S, not failed: the budget of the calls did not stop it"
                    (plist-get result :state))
            failures))
    (unless (<= (length tool-ends) yeah-check--budget)
      (push (format "the run made %d calls of the tools and the budget was %d: the budget of the calls did not bound the run"
                    (length tool-ends) yeah-check--budget)
            failures))
    (unless demands
      (push "the run never asked for its report: the journal holds no demand"
            failures))
    (unless unfinished
      (push "the journal holds no record of the end of the run"
            failures))
    (unless (and unfinished
                 (string-match-p "budget of the calls"
                                 (format "%s" (or (plist-get (car unfinished) :payload) ""))))
      (push "the journal does not say that the budget of the calls was the reason of the end"
            failures))
    failures))

(let ((failures (yeah-check--failures (yeah-check--run))))
  (dolist (failure failures)
    (message "calls: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-run-that-spends-its-call-budget-asks-for-its-report.el ends here
