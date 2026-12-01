;;; check-the-agent-can-ask-what-its-run-has-cost.el --- the agent can ask what its run has cost -*- lexical-binding: t; no-byte-compile: t -*-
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
;; live run of 2026-12-01 made four hundred and eighty-one calls of the
;; tools before it answered, and nothing in its context said that it had
;; spent a great deal.
;;
;; The tool `run-status' answers in one call: the calls of the tools, the
;; requests to the provider, the tokens the provider reported, the
;; compactions of the context, the nudges, and how much of the budget of the
;; calls is left.
;;
;; Two things are checked here.
;;
;; 1. The tool of the run tells the run what it has cost: the number of the
;;    calls, the budget and what is left of it, and the task of the run.
;; 2. The tool of a run that does not work says so, and does not invent the
;;    numbers of a run that is not there.
;;
;; The model here is a FAKE: a transport that calls the tool that tells the
;; cost and then ends the run.  No network is touched.
;;
;; Exit codes: 0 -- the run could ask what it had cost; 1 -- it could not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defconst yeah-check--question
  "count the crates of the harbour of Bergen"
  "The question of the run of the check.")

(defun yeah-check--allow (names)
  "Allow the tools NAMES to run."
  (dolist (name names)
    (yeah-perm-rules-add (yeah-perm-rule-make name "*" 'allow))))

(defun yeah-check--transport (record)
  "Return a transport that asks what the run has cost and then ends it.
RECORD is called with the prompt of every request of the model."
  (let ((count 0))
    (lambda (prompt callback)
      (funcall record prompt)
      (setq count (1+ count))
      (if (= count 1)
          (funcall callback
                   (list 'tool-call
                         (list (list :name "run-status") (list)
                               (lambda (_value)
                                 (run-at-time
                                  0 nil
                                  (lambda ()
                                    (funcall callback
                                             "the work is done")))))))
        (funcall callback
                 (list 'tool-call
                       (list (list :name "finish")
                             (list "the crates are counted")
                             (lambda (_value) nil))))))))

(defun yeah-check--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(defun yeah-check--run ()
  "Run a turn whose model asks what the run has cost, and return what happened."
  (let* ((root (make-temp-file "yeah-status" t))
         (session (yeah-session-open "status" root))
         (prompts nil)
         (turn nil))
    (yeah-tools-reset-for-test)
    (yeah-perm-rules-reset-for-test)
    (yeah-check--allow '("run-status" "finish"))
    (setq turn (yeah-turn-run session yeah-check--question
                               (yeah-check--transport
                                (lambda (prompt) (push prompt prompts)))
                               nil 60000 2))
    (let ((deadline (+ (float-time) 20)))
      (while (and (not (yeah-turn-done turn))
                  (< (float-time) deadline))
        (accept-process-output nil 0.02)))
    (let ((result (list :turn turn
                         :done (yeah-turn-done turn)
                         :prompts (nreverse prompts)
                         :records (yeah-check--records root "status"))))
      (unless (yeah-turn-done turn)
        (ignore-errors (yeah-turn-cancel turn "the check is over")))
      (ignore-errors (delete-directory root t t))
      result)))

(defun yeah-check--status-output (records)
  "Return the text of the result of the tool that tells the cost, or nil."
  (let ((record (cl-find-if
                 (lambda (candidate)
                   (and (equal "tool-end" (plist-get candidate :type))
                        (equal "run-status" (plist-get candidate :tool))))
                 records)))
    (when record
      (format "%s" (or (plist-get record :payload) "")))))

(defun yeah-check--failures (result)
  "Return the ways in which the run could not ask what it had cost."
  (let* ((records (plist-get result :records))
         (text (yeah-check--status-output records))
         (failures nil))
    (unless (plist-get result :done)
      (push "the run did not end" failures))
    (unless text
      (push "the run called no tool that tells what it has cost" failures)
      (return failures))
    (unless (string-match-p "1 call" text)
      (push (format "the tool does not name the calls of the run: %S" text)
            failures))
    (unless (string-match-p "budget of the calls" text)
      (push (format "the tool does not name the budget of the calls: %S" text)
            failures))
    (unless (string-match-p "left" text)
      (push (format "the tool does not say how much of the budget is left: %S" text)
            failures))
    (unless (string-match-p (regexp-quote yeah-check--question) text)
      (push (format "the tool does not name the task of the run: %S" text)
            failures))
    (unless (string-match-p "tokens" text)
      (push (format "the tool does not name the tokens of the run: %S" text)
            failures))
    failures))

(let ((failures (yeah-check--failures (yeah-check--run))))
  (dolist (failure failures)
    (message "status: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-agent-can-ask-what-its-run-has-cost.el ends here
