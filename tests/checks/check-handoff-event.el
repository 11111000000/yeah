;;; check-handoff-event.el --- the handoff chain reads from the journal -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; Wave i119: a chain of micro-runs is a fact of the journal, not a
;; memory of the controller.  The check writes two turns of a chain --
;; the first ends with a `handoff' event that names its depth and the
;; input that queued it, the second is the continuation -- and reads
;; the journal back through the runs query.  The chain must be named
;; by the fields the events froze: the depth, the parent input, and a
;; terminal state that is not a failure.
;;
;; Control: hiding the handoff type from the vocabulary breaks the
;; write itself; removing the handoff clause from the runs scan reds
;; the chain check below with a runs text that names no micro-run.
;;
;; Exit codes: 0 -- the chain reads back; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-events)
(require 'yeah-journal-query)
(require 'yeah-session)

(defun yeah-check--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(defun yeah-check--turn (session turn-id &optional handoff)
  "Write the records of one micro-run named TURN-ID into SESSION.
When HANDOFF is non-nil, the run ends with a handoff that carries the
frozen chain fields; otherwise it ends completed."
  (yeah-events-write-with-context
   session "turn-start"
   (list :run_id turn-id :turn_id (format "%s-turn-1" turn-id))
   :turn_id (format "%s-turn-1" turn-id)
   :prompt "do the large task")
  (yeah-events-write-with-context
   session "request-started"
   (list :run_id turn-id :turn_id (format "%s-turn-1" turn-id))
   :turn_id (format "%s-turn-1" turn-id))
  (yeah-events-write-with-context
   session "usage"
   (list :run_id turn-id :turn_id (format "%s-turn-1" turn-id))
   :input 100 :output 40)
  (when handoff
    (yeah-events-write-with-context
     session "handoff"
     (list :run_id turn-id
           :turn_id (format "%s-turn-1" turn-id)
           :tool_call_id (format "%s-call-1" turn-id))
     :summary "the survey of the module is done"
     :next_step "write the report of the module"
     :state "the module map: lib/yeah-turn.el owns the loop"
     :remaining_risk "the report may name a file that moves"
     :depth 1
     :parent_input_id "input-the-first"))
  (yeah-events-write-with-context
   session "turn-end"
   (list :run_id turn-id :turn_id (format "%s-turn-1" turn-id))
   :turn_id (format "%s-turn-1" turn-id)
   :state (if handoff "handed-off" "completed")))

(let ((failures nil)
      (root (make-temp-file "yeah-handoff-chain" t)))
  (unwind-protect
      (let ((session (yeah-session-open "handoff-chain" root)))
        ;; Two turns of one chain: the first hands off, the second is
        ;; the continuation the controller queued.
        (yeah-check--turn session "run-the-first" 'handoff)
        (yeah-check--turn session "run-the-second")
        (let* ((runs (yeah-journal-query--runs
                      (expand-file-name "sessions/handoff-chain.jsonl" root)))
               (first (cl-find-if
                       (lambda (entry)
                         (equal "run-the-first-turn-1" (plist-get entry :turn_id)))
                       runs))
               (second (cl-find-if
                        (lambda (entry)
                          (equal "run-the-second-turn-1" (plist-get entry :turn_id)))
                        runs))
               (text (yeah-journal-query--runs-text
                      (expand-file-name "sessions/handoff-chain.jsonl" root)
                      runs)))
          ;; The first run ended as a transition, not a failure.
          (unless (equal "handed-off" (plist-get first :terminal))
            (push (format "the first run reads as %S, expected handed-off"
                          (plist-get first :terminal))
                  failures))
          ;; The chain travels in the fields the event froze.
          (unless (= 1 (plist-get first :micro-run-depth))
            (push (format "the first run names depth %S, expected 1"
                          (plist-get first :micro-run-depth))
                  failures))
          (unless (equal "input-the-first" (plist-get first :parent-input))
            (push (format "the first run names parent %S, expected input-the-first"
                          (plist-get first :parent-input))
                  failures))
          ;; The continuation carries no chain fields of its own.
          (unless (equal "completed" (plist-get second :terminal))
            (push (format "the second run reads as %S, expected completed"
                          (plist-get second :terminal))
                  failures))
          (unless (null (plist-get second :micro-run-depth))
            (push "the second run, an ordinary turn, names a micro-run depth"
                  failures))
          ;; The runs text names the chain a person can read.
          (unless (string-match-p "micro-run 1" text)
            (push "the runs text does not name the micro-run" failures))
          (unless (string-match-p "input-the-first" text)
            (push "the runs text does not name the parent input" failures))))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "handoff-chain: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-handoff-event.el ends here
