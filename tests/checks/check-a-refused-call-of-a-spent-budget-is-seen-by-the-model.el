;;; check-a-refused-call-of-a-spent-budget-is-seen-by-the-model.el --- the model reads the refusal of a call the budget did not allow -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License,2.0.

;;; Commentary:
;;
;; The budget of the calls of a run bounds the work of the run, and a run
;; that spends it must end.  The live run of 2026-12-01 spent the budget of
;; two hundred calls, and the run asked the model for its report twice --
;; and both calls were swallowed: the journal held no request and no
;; refusal, the model saw the demand and no answer to its own question, and
;; the report was never written.
;;
;; The refusal of the system of permissions reaches the model as the result
;; of the call that was refused.  The refusal of the budget of the calls
;; must reach the model the same way: at the place of the call, where the
;; model looks for the answer to its question.
;;
;; Three things are checked here.
;;
;; 1. The model reads the refusal: the value that the fake model got as the
;;    result of its call names the budget and tells the model to report.
;; 2. The journal holds the refusal at the place of the call: the request
;;    of the call, the refusal of it, and the refusal is a failure and not
;;    a result.
;; 3. The refusal is bounded: a model that asks again and again ends the
;;    run, and the journal says that the budget of the calls was the
;;    reason -- the delivery line of the calls since wave i155, which is
;;    the calls budget's own refusal at the reserve it keeps for the
;;    answer.
;;
;; The model here is a FAKE: a transport that calls a tool again and again
;; and never calls the tool that ends the run.  No network is touched and
;; no tool runs.
;;
;; Exit codes: 0 -- the model read the refusal and the run ended; 1 -- it
;; did not.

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

(defun yeah-check--answer (counter callback values)
  "Answer the model with another call of the tool, and count the answer.
COUNTER is the cell that holds the number of the answers the model gave,
VALUES is the cell that holds what the model read as the result of its calls.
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
                         (lambda (value)
                           (setcdr values (cons value (cdr values)))
                           (run-at-time
                            0 nil
                            (lambda ()
                              (yeah-check--answer counter callback values)))))))))

(defun yeah-check--transport (counter values)
  "Return a transport whose model calls the tool again and again.
COUNTER is the cell that holds the number of the answers the model gave,
VALUES is the cell that holds what the model read as the result of its calls.
The model never calls the tool that ends the run: the run must refuse the
call and must end without a report."
  (lambda (_prompt callback)
    (yeah-check--answer counter callback values)))

(defun yeah-check--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(defun yeah-check--run ()
  "Run a turn whose model never reports, and return what happened."
  (let* ((root (make-temp-file "yeah-refusal" t))
         (session (yeah-session-open "refusal" root))
         (counter (cons 0 0))
         (values (cons nil nil))
         (turn nil))
    (yeah-check--probe)
    (setq turn (yeah-turn-run session "do the thing"
                               (yeah-check--transport counter values)
                               nil 60000 2 nil nil nil nil nil nil nil
                               yeah-check--budget))
    (let ((deadline (+ (float-time) 20)))
      (while (and (not (yeah-turn-done turn))
                  (< (float-time) deadline))
        (accept-process-output nil 0.02)))
    (let ((result (list :calls (cdr counter)
                         :values (nreverse (cdr values))
                         :state (yeah-turn-state turn)
                         :done (yeah-turn-done turn)
                         :error (yeah-turn-error turn)
                         :records (yeah-check--records root "refusal"))))
      (unless (yeah-turn-done turn)
        (ignore-errors (yeah-turn-cancel turn "the check is over")))
      (ignore-errors (delete-directory root t t))
      result)))

(defun yeah-check--records-of-type (records type)
  "Return the records of TYPE in RECORDS."
  (cl-remove-if-not (lambda (record)
                      (equal type (plist-get record :type)))
                    records))

(defun yeah-check--refusals (records)
  "Return the records of the calls that were refused in RECORDS.
A refused call is a call that the run did not let run: its record says
that it failed, and the payload of it is what the model read."
  (cl-remove-if-not (lambda (record)
                      (eq (plist-get record :ok) :false))
                    (yeah-check--records-of-type records "tool-end")))

(defun yeah-check--refusal-text (record)
  "Return the text the model read as the result of the refused RECORD."
  (format "%s" (or (plist-get record :payload) "")))

(defun yeah-check--failures (result)
  "Return the ways in which the model did not read the refusal of its call."
  (let* ((records (plist-get result :records))
         (values (plist-get result :values))
         (requests (yeah-check--records-of-type records "tool-request"))
         (refusals (yeah-check--refusals records))
         (read (cl-remove-if-not
                (lambda (value)
                  (and (stringp value)
                       (string-match-p "refused" value)))
                values))
         (unfinished (yeah-check--records-of-type records "unfinished"))
         (failures nil))
    (unless read
      (push (format "the model read no refusal: it got %d answers and none of them says that the call was refused"
                    (length values))
            failures))
    (unless (cl-some (lambda (value)
                       (and (string-match-p "budget of the calls" value)
                            (string-match-p "finish" value)))
                     read)
      (push (format "the model read a refusal that does not name the budget of the calls and the report: %s"
                    (if read (format "%s" (car read)) "none"))
            failures))
    (unless requests
      (push "the journal holds no request of the call that was refused"
            failures))
    (unless refusals
      (push "the journal holds no refusal of the call: the refusal is not at the place of the call"
            failures))
    (unless (and refusals
                 (string-match-p "budget of the calls"
                                 (yeah-check--refusal-text (car refusals))))
      (push "the refusal in the journal does not name the budget of the calls"
            failures))
    (unless (and refusals requests
                 (cl-find-if (lambda (request)
                               (eq (plist-get request :id)
                                   (plist-get (car refusals) :parent_event_id)))
                             requests))
      (push "the refusal in the journal is not the answer to the request of the call"
            failures))
    (unless (eq 'failed (plist-get result :state))
      (push (format "the run ended in %S, not failed: the refusal did not bound the run"
                    (plist-get result :state))
            failures))
    (unless (and unfinished
                 (string-match-p
                  "budget of the calls\\|delivery line of the calls"
                                 (format "%s" (or (plist-get (car unfinished) :payload) ""))))
      (push "the journal does not say that the budget of the calls was the reason of the end"
            failures))
    failures))

(let ((failures (yeah-check--failures (yeah-check--run))))
  (dolist (failure failures)
    (message "refusal: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-refused-call-of-a-spent-budget-is-seen-by-the-model.el ends here
