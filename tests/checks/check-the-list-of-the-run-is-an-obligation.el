;;; check-the-list-of-the-run-is-an-obligation.el --- the list of the run is an obligation -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The task list of a run is the plan of the model.  A model that closed
;; every task of its plan and then calls another tool contradicts itself:
;; the live run of 2026-12-01 closed the task that held its report and went
;; on with the work for twenty minutes, and the run asked it for the report
;; only when the budget of the calls ran out.
;;
;; The run asks the model for its report as soon as the list says that the
;; work is done.  The model may answer in two ways: it calls "finish" and
;; the run ends, or it adds a task for the work that is left and does it.
;;
;; Four things are checked here.
;;
;; 1. The tasks belong to the run that wrote them: the list of the run is
;;    the list that the run wrote, and a task of another run is not in it.
;; 2. The run asks for the report when every task of the list is done and
;;    the model calls another tool: the journal holds the demand.
;; 3. The tool the model asked for did not run: the list is an obligation
;;    and not a piece of advice.
;; 4. The model that answers the demand with "finish" ends the run.
;;
;; The model here is a FAKE: a transport that plays the script of the
;; check.  No network is touched and no tool of the world runs.
;;
;; Exit codes: 0 -- the run asked for the report and ended; 1 -- it did not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-todo)
(require 'yeah-turn)

(defconst yeah-check--task "read the project"
  "The task the fake model adds to the list of the run.")

(defconst yeah-check--answer-limit 12
  "How many answers the fake model gives before it stops.
The limit is the safety net of the check: a run that does not end by itself
must not hang the check.")

(defun yeah-check--probe ()
  "Register the tools the fake model calls, and allow them."
  (yeah-tools-reset-for-test)
  (yeah-perm-rules-reset-for-test)
  ;; The built-ins are registered by the reset: the tools of the task list
  ;; and the tool that ends the run are among them.
  (yeah-tools-register
   (list :name "probe" :description "probe"
         :input (list (list :name "step" :type 'string))
         :handler (lambda (step) (format "the output of the probe %s" step))))
  (dolist (name '("todo_add" "todo_update" "todo_list" "probe" "finish"))
    (yeah-perm-rules-add (yeah-perm-rule-make name "*" 'allow))))

(defun yeah-check--call (name args continuation)
  "Return the tool call of the model: NAME with ARGS and CONTINUATION.
The continuation is what brings the next answer of the model: the provider
sends the next message when the result of the tool has reached it, and the
fake provider is no different."
  (list (list :name name) args continuation))

(defun yeah-check--answer (counter callback)
  "Answer the model with the next call of the script of the check.
COUNTER is the cell that holds the number of the answers the model gave.
The script of the check is:
  1. add a task to the list of the run;
  2. close that task, so that every task of the list is done;
  3. call a tool that the list does not name -- the run must ask for the
     report instead of running it;
  4. call `finish' with the report, and the run ends."
  (setcdr counter (1+ (cdr counter)))
  (let* ((step (cdr counter))
         (next (lambda (_value)
                 (run-at-time
                  0 nil
                  (lambda ()
                    (yeah-check--answer counter callback)))))
         (call nil))
    (cond
     ((= step 1)
      (setq call (yeah-check--call "todo_add" (list yeah-check--task) next)))
     ((= step 2)
      (setq call (yeah-check--call "todo_update" (list "1" "done") next)))
     ((= step 3)
      (setq call (yeah-check--call "probe"
                                   (list "work the list does not name")
                                   next)))
     ((< step yeah-check--answer-limit)
      (setq call (yeah-check--call "finish" (list "the report of the run")
                                   next)))
     (t nil))
    (when call
      (funcall callback (list 'tool-call call)))))

(defun yeah-check--transport (counter)
  "Return a transport that plays the script of the check.
COUNTER is the cell that holds the number of the answers the model gave."
  (lambda (_prompt callback)
    (yeah-check--answer counter callback)))

(defun yeah-check--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(defun yeah-check--run ()
  "Run a turn whose model closes its list and then asks for one more tool.
Return what happened: the state of the run, the records of its journal and
the number of the answers the model gave."
  (let* ((root (make-temp-file "yeah-todo" t))
         (session (yeah-session-open "todo" root))
         (counter (cons 0 0))
         (turn nil))
    (yeah-check--probe)
    (setq turn (yeah-turn-run session "do the thing"
                               (yeah-check--transport counter)
                               nil 60000 2 nil nil nil nil nil nil nil))
    (let ((deadline (+ (float-time) 20)))
      (while (and (not (yeah-turn-done turn))
                  (< (float-time) deadline))
        (accept-process-output nil 0.02)))
    (let ((result (list :answers (cdr counter)
                         :state (yeah-turn-state turn)
                         :done (yeah-turn-done turn)
                         :error (yeah-turn-error turn)
                         :records (yeah-check--records root "todo"))))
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
  "Return the records of the calls of the tools in RECORDS."
  (yeah-check--records-of-type records "tool-end"))

(defun yeah-check--failures (result)
  "Return the ways in which the run did not ask for its report and end."
  (let* ((records (plist-get result :records))
         (tool-ends (yeah-check--tool-ends records))
         (probes (cl-remove-if-not
                  (lambda (record)
                    ;; A call that the run refused did not run: the record
                    ;; of it says that it failed, and the refusal of it is
                    ;; what the model reads.
                    (and (equal "probe" (plist-get record :tool))
                         (not (eq (plist-get record :ok) :false))))
                  tool-ends))
         (refused-probes (cl-remove-if-not
                           (lambda (record)
                             (and (equal "probe" (plist-get record :tool))
                                  (eq (plist-get record :ok) :false)))
                           tool-ends))
         (todos (yeah-check--records-of-type records "todo"))
         (demands (cl-remove-if-not
                    (lambda (record)
                      (and (equal "nudge" (plist-get record :type))
                           (string-match-p "Every task of your list is done"
                                           (format "%s" (or (plist-get record :payload) "")))))
                    (yeah-check--records-of-type records "nudge")))
         (finishes (yeah-check--records-of-type records "finish"))
         (failures nil))
    (unless (plist-get result :done)
      (push (format "the run did not end: the model gave %d answers and the run went on"
                    (plist-get result :answers))
            failures))
    (unless (eq 'completed (plist-get result :state))
      (push (format "the run ended in %S, not completed: the list of the run was not an obligation"
                    (plist-get result :state))
            failures))
    (unless todos
      (push "the journal holds no task of the run: the list of the run is empty"
            failures))
    (unless (cl-every (lambda (record)
                        (stringp (plist-get record :run_id)))
                      todos)
      (push "the tasks of the run do not name the run they belong to"
            failures))
    (unless demands
      (push "the run never asked for the report: the journal holds no demand"
            failures))
    (when probes
      (push (format "the tool the list does not name ran %d times: the list of the run was only advice"
                    (length probes))
            failures))
    (unless refused-probes
      (push "the journal holds no refusal of the tool the list does not name: the model saw no answer to its call"
            failures))
    (unless finishes
      (push "the journal holds no record of the finish of the run"
            failures))
    failures))

(let ((failures (yeah-check--failures (yeah-check--run))))
  (dolist (failure failures)
    (message "list: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-list-of-the-run-is-an-obligation.el ends here
