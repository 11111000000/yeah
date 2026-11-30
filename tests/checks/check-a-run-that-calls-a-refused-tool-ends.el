;;; check-a-run-that-calls-a-refused-tool-ends.el --- a run that calls a refused tool ends -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A run that calls a tool that was refused must end.  The budget of the
;; nudges pays for the answers of the model in words, and a call that the
;; permission system refused is not an answer in words: the budget of the
;; nudges was never spent by it, so the run asked the model again, and the
;; model called the same refused tool again, and the run went on for ever.
;;
;; The kernel gives the run a budget of the refusals.  When the budget is
;; spent the run ends as a failed run, and the journal says what stopped it:
;; the tool that was refused, and why it was refused.
;;
;; The model here is a FAKE: a transport that calls the refused tool again
;; and again.  No network is touched and no tool runs.
;;
;; Exit codes: 0 -- the run ended on the refusals; 1 -- it did not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defconst yeah-check--tool-limit 20
  "How many calls the fake model makes before it stops.
The limit is the safety net of the check: a run that does not end must not
hang the check, and the check must fall by its own assertion and not by the
timeout of the harness.")

(defun yeah-check--probe ()
  "Register the tool the fake model calls, and refuse it."
  (yeah-tools-reset-for-test)
  (yeah-perm-rules-reset-for-test)
  (yeah-tools-register
   (list :name "probe" :description "probe" :input nil
         :handler (lambda () "the tool ran")))
  (yeah-perm-rules-add (yeah-perm-rule-make "probe" "*" 'deny)))

(defun yeah-check--ask-tool (counter callback)
  "Ask the model for the refused tool again, through CALLBACK.
COUNTER is a cell that holds the number of the requests the model made.
The model stops at the limit of the check: a run that does not end by itself
must not hang the check."
  (setcdr counter (1+ (cdr counter)))
  (when (< (cdr counter) yeah-check--tool-limit)
    (funcall callback
             (list 'tool-call
                   (list (list :name "probe") (list)
                         (lambda (_value)
                           (yeah-check--ask-tool counter callback)))))))

(defun yeah-check--transport (counter)
  "Return a transport whose model calls the refused tool again and again.
COUNTER is the cell that holds the number of the requests the model made."
  (lambda (_prompt callback)
    (yeah-check--ask-tool counter callback)))

(defun yeah-check--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(defun yeah-check--run ()
  "Run a turn whose model calls the refused tool, and return what happened.
The result is a plist with :calls, the number of the calls the model made,
:state, the state of the run, :done, whether the run ended, and :records,
the records of the journal of the run."
  (let* ((root (make-temp-file "yeah-refusal" t))
         (session (yeah-session-open "refusal" root))
         (counter (cons 0 0))
         (turn nil))
    (yeah-check--probe)
    (setq turn (yeah-turn-run session "do the thing"
                               (yeah-check--transport counter)
                               nil 60000 2))
    (let ((deadline (+ (float-time) 5)))
      (while (and (not (yeah-turn-done turn))
                  (< (float-time) deadline))
        (accept-process-output nil 0.02)))
    (let ((result (list :calls (cdr counter)
                         :state (yeah-turn-state turn)
                         :done (yeah-turn-done turn)
                         :records (yeah-check--records root "refusal"))))
      (unless (yeah-turn-done turn)
        (ignore-errors (yeah-turn-cancel turn "the check is over")))
      (ignore-errors (delete-directory root t t))
      result)))

(defun yeah-check--unfinished (records)
  "Return the payload of the record of a run that did not finish, or nil."
  (let ((record (cl-find-if
                 (lambda (candidate)
                   (equal "unfinished" (plist-get candidate :type)))
                 records)))
    (when record
      (plist-get record :payload))))

(defun yeah-check--failures (result)
  "Return the ways in which the run of RESULT did not end as it must."
  (let* ((calls (plist-get result :calls))
         (state (plist-get result :state))
         (records (plist-get result :records))
         (payload (yeah-check--unfinished records))
         (failures nil))
    (unless (plist-get result :done)
      (push (format "the run did not end: the model called the refused tool %d times and the run went on"
                    calls)
            failures))
    (unless (eq 'failed state)
      (push (format "the run ended in %S, not failed: the refusals did not stop it"
                    state)
            failures))
    (unless (and (stringp payload)
                 (string-match-p "probe" payload))
      (push (format "the journal does not name the tool that was refused: %S" payload)
            failures))
    (unless (and (stringp payload)
                 (string-match-p "refused" payload))
      (push (format "the journal does not say that the tool was refused: %S" payload)
            failures))
    (when (> calls yeah-check--tool-limit)
      (push (format "the model called the refused tool %d times: the budget of the refusals did not bound the run"
                    calls)
            failures))
    failures))

(let ((failures (yeah-check--failures (yeah-check--run))))
  (dolist (failure failures)
    (message "refusal: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-run-that-calls-a-refused-tool-ends.el ends here
