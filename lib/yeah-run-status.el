;;; yeah-run-status.el --- what the run of the model has cost so far -*- lexical-binding: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A model that cannot see the cost of its run cannot stop in time.  The
;; live run of 2026-12-01 answered a question about the session it had just
;; run with an analysis of the project, and it had made four hundred and
;; eighty-one calls of the tools before it answered; nothing in its context
;; said that it had spent a great deal, and nothing in the registry told it
;; that it could ask.
;;
;; The tool `run-status' answers the question in one call: how many calls
;; the run has made, how many requests it has sent, what the provider has
;; reported for them, how much of the budget of the calls is left, and what
;; the run was asked to do.  It reads nothing of the world and changes
;; nothing.

;;; Code:

(require 'yeah-run-context)

(defun yeah-run-status--minutes (seconds)
  "Return SECONDS as a number of minutes, with one digit after the point."
  (/ (or seconds 0) 60.0))

(defun yeah-run-status--text (facts)
  "Return the text that tells what the run of FACTS has cost.
FACTS is the plist of the facts of the run; nil is the run that is not
working now."
  (if (null facts)
      "No run is working now: this tool is called by a run, and the run of a
call of a tool is the run that called it."
    (let* ((calls (plist-get facts :calls))
           (requests (plist-get facts :requests))
           (budget (plist-get facts :budget))
           (question (plist-get facts :question)))
      (concat
       (format "The run so far: %d calls of the tools, %d requests to the provider, %.1f minutes."
               calls requests (yeah-run-status--minutes (plist-get facts :elapsed)))
       (if (and (numberp budget) (> budget 0))
           (format " Budget of the calls: %d; spent: %d; left: %d.\n"
                   budget calls (max 0 (- budget calls)))
         " The budget of the calls is not set.\n")
       (format "Tokens the provider reported: %d in, %d out. Compactions of the context: %d. Nudges: %d.\n"
               (plist-get facts :input-tokens)
               (plist-get facts :output-tokens)
               (plist-get facts :compactions)
               (plist-get facts :nudges))
       (if (and (stringp question) (not (string-blank-p question)))
           (concat "The task of the run:\n" question)
         "The task of the run is not known here.")))))

(defun yeah-run-status-tools ()
  "Return the specification of the tool that tells what the run has cost."
  (list
   (list :name "run-status"
         :description
         "Tell what this run has cost so far: the calls of the tools it has made, the requests it has sent to the provider, the tokens the provider reported, the compactions of its context, the nudges it has received, and how much of the budget of its calls is left. Call it when you need to know whether the work is nearly done; it reads nothing and changes nothing."
         :input nil
         :kind "read"
         :risk "read"
         :handler (lambda () (yeah-run-status--text (yeah-run-context-facts))))))

(provide 'yeah-run-status)
;;; yeah-run-status.el ends here
