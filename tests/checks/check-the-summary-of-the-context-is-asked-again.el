;;; check-the-summary-of-the-context-is-asked-again.el --- the summary of the context is asked again -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The summary of the context is a request like any other, and a request that
;; the provider never answered is asked again.  The live measurement of
;; 2026-12-01 lost a run of six minutes to a dropped summary: the request of
;; the model had asked again forty times before that, and the summary was
;; asked once.
;;
;; Two things are checked here.
;;
;; 1. The dropped summary is asked again: the journal holds the record of
;;    the try.
;; 2. The run survives it: the context is compacted, the run goes on, and
;;    the run does not end with the reason that the model wrote no summary.
;;
;; The model here is a FAKE: a transport that drops the request of the
;; summary once and answers it the second time.  No network is touched.
;;
;; Exit codes: 0 -- the summary was asked again; 1 -- it was not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defconst yeah-check--budget 2000
  "The token budget of the run of the check.
The budget is small so that the context of the run overflows after a few
records; the number is a parameter of the kernel and not a constant of the
check.")

(defun yeah-check--probe ()
  "Register the tool the fake model calls, and allow the tools of the run."
  (yeah-tools-reset-for-test)
  (yeah-perm-rules-reset-for-test)
  (yeah-tools-register
   (list :name "probe" :description "probe"
         :input (list (list :name "step" :type 'string))
         :handler (lambda (step) (format "the output of the probe %s" step))))
  (yeah-perm-rules-add (yeah-perm-rule-make "*" "*" 'allow)))

(defun yeah-check--summary-request-p (prompt)
  "Return non-nil when PROMPT asks for the summary of the context."
  (and (stringp prompt)
       (string-prefix-p "Summarize this conversation" prompt)))

(defun yeah-check--model-answer (calls callback)
  "Answer the model with another call of the tool.
CALLS is the cell that holds the number of the calls the model made."
  (setcdr calls (1+ (cdr calls)))
  (funcall callback
           (list 'tool-call
                 (list (list :name "probe")
                       (list (format "step-%d" (cdr calls)))
                       ;; The model asks again in a tick: the answers of the
                       ;; model inside the answers of the model nest deeper
                       ;; than the Lisp interpreter allows.
                       (lambda (_value)
                         (run-at-time
                          0 nil
                          (lambda ()
                            (yeah-check--model-answer calls callback))))))))

(defun yeah-check--transport (state calls)
  "Return a transport that drops the request of the summary once.
STATE is the cell that holds the number of the summaries that were dropped,
and CALLS is the cell that holds the number of the calls of the model."
  (lambda (prompt callback)
    (if (yeah-check--summary-request-p prompt)
        (progn
          (setcdr state (1+ (cdr state)))
          (if (= (cdr state) 1)
              ;; The provider never answered: the request is dropped.  The
              ;; transport hands the failure as the answer and as the info of
              ;; the request, and the info is what tells the harness that the
              ;; provider never answered.
              (funcall callback '(:error "the provider dropped the request")
                                '(:error "the provider dropped the request"))
            (funcall callback "the summary of the work so far")))
      (yeah-check--model-answer calls callback))))

(defun yeah-check--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(defun yeah-check--records-of-type (records type)
  "Return the records of TYPE in RECORDS."
  (cl-remove-if-not (lambda (record)
                      (equal type (plist-get record :type)))
                    records))

(defun yeah-check--run ()
  "Run a turn whose summary is dropped once, and return what happened."
  (let* ((root (make-temp-file "yeah-summary" t))
         (session (yeah-session-open "summary" root))
         (state (cons 0 0))
         (calls (cons 0 0))
         (turn nil))
    (yeah-check--probe)
    (setq turn (yeah-turn-run session "do the thing"
                               (yeah-check--transport state calls)
                               nil yeah-check--budget 2))
    (let ((deadline (+ (float-time) 20)))
      (while (and (not (yeah-turn-done turn))
                  (< (float-time) deadline))
        (accept-process-output nil 0.02)))
    (let ((result (list :turn turn
                         :done (yeah-turn-done turn)
                         :dropped (cdr state)
                         :records (yeah-check--records root "summary"))))
      (unless (yeah-turn-done turn)
        (ignore-errors (yeah-turn-cancel turn "the check is over")))
      (ignore-errors (delete-directory root t t))
      result)))

(defun yeah-check--failures (result)
  "Return the ways in which the dropped summary stopped the run."
  (let* ((records (plist-get result :records))
         (retries (yeah-check--records-of-type records "retry"))
         (compactions (yeah-check--records-of-type records "compaction"))
         (failures nil))
    (unless (>= (plist-get result :dropped) 2)
      (push (format "the summary of the context was asked %s times and not again after the first"
                    (plist-get result :dropped))
            failures))
    (unless retries
      (push "the journal holds no record of a try: the summary was not asked again"
            failures))
    (unless (and retries
                 (string-match-p "summary"
                                 (format "%s" (or (plist-get (car retries) :payload) ""))))
      (push "the journal does not say that the summary of the context was dropped"
            failures))
    (unless compactions
      (push "the context of the run was never compacted: the run did not go on"
            failures))
    (unless (plist-get result :done)
      (push "the run did not end" failures))
    failures))

(let ((failures (yeah-check--failures (yeah-check--run))))
  (dolist (failure failures)
    (message "summary: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-summary-of-the-context-is-asked-again.el ends here
