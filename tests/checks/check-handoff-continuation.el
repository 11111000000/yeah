;;; check-handoff-continuation.el --- a handed-off run continues itself -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; Wave i119, the end-to-end road of the controller: a run whose model
;; calls `handoff' ends in `handed-off', and the controller queues the
;; next micro-run by itself and starts it -- the person submits one
;; task, the journal holds the chain, and the queue is a file, so a
;; restart loses nothing.
;;
;; The model is a FAKE: a transport whose first run calls the real
;; `handoff' tool and whose continuation answers in words.  No network
;; is touched.
;;
;; Control: breaking the controller continuation (skip the enqueue when
;; the depth is past zero) reds the check with no continuation on the
;; record; removing the chain limit reds the limit probes; hiding the
;; handoff event reds the chain read.
;;
;; Exit codes: 0 -- the chain ran and reads back; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-control)
(require 'yeah-events)
(require 'yeah-input)
(require 'yeah-session)
(require 'yeah-turn)

(defun yeah-check--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(defun yeah-check--of-type (records type)
  "Return the records of TYPE in RECORDS."
  (cl-remove-if-not (lambda (record) (equal type (plist-get record :type)))
                    records))

(defun yeah-check--wait (control)
  "Wait until the controller of the check is idle, or twenty seconds pass."
  (let ((deadline (+ (float-time) 20)))
    (while (and (or (yeah-control-active-turn control)
                    (/= 0 (yeah-check--pending-count control)))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(defun yeah-check--pending-count (control)
  "Return the number of pending asks CONTROL holds."
  (cl-count-if (lambda (input) (eq 'ask (plist-get input :kind)))
               (yeah-control-pending control)))

(let* ((failures nil)
       (root (make-temp-file "yeah-handoff-cont" t))
       (yeah-input-directory root)
       (session (yeah-session-open "handoff-cont" root))
       (asks 0)
       ;; The fake model: the first run calls the real handoff tool,
       ;; the continuation answers in words and the unsupervised run
       ;; ends completed on it.
       (transport
        (lambda (_prompt callback)
          (setq asks (1+ asks))
          (cond
           ((= asks 1)
            (funcall callback
                     (list 'tool-call
                           (list (list :name "handoff")
                                 (list "the survey of the module is done"
                                       "write the report of the module"
                                       "the module map: lib/yeah-turn.el owns the loop"
                                       "the report may name a file that moves")
                                 nil))))
           (t
            (funcall callback
                     "The report of the module is written, and the task is done.")))))
       (control (yeah-control-new session transport nil 60000 0))
       (first-id nil))
  (unwind-protect
      (progn
        ;; One submission from the person: the whole chain follows.
        (setq first-id (yeah-control-submit control "do the large task"))
        (yeah-check--wait control)
        (when-let* ((run (yeah-control-active-turn control)))
          (unless (yeah-turn-done run)
            (ignore-errors (yeah-turn-cancel run "the check is over"))))
        (let* ((records (yeah-check--records root "handoff-cont"))
               (handoffs (yeah-check--of-type records "handoff"))
               (turn-ends (yeah-check--of-type records "turn-end"))
               (queued (yeah-check--of-type records "input-queued"))
               (taken (yeah-check--of-type records "input-taken")))
          ;; The first run handed off, and the journal holds the event
          ;; with the frozen chain fields.
          (unless (= 1 (length handoffs))
            (push (format "the journal holds %d handoff events, expected 1"
                          (length handoffs))
                  failures))
          (when handoffs
            (unless (= 0 (plist-get (car handoffs) :depth))
              (push "the handoff does not name depth 0" failures))
            (unless (equal first-id (plist-get (car handoffs) :parent_input_id))
              (push "the handoff does not name the parent input" failures)))
          ;; The first turn ended handed-off; the second completed.
          (unless (cl-find-if
                   (lambda (record) (equal "handed-off" (plist-get record :state)))
                   turn-ends)
            (push "no turn ended handed-off" failures))
          (unless (cl-find-if
                   (lambda (record) (equal "completed" (plist-get record :state)))
                   turn-ends)
            (push "the continuation did not end completed" failures))
          ;; The controller queued the continuation by itself, and the
          ;; queue named it a micro-run.
          (unless (= 2 (length queued))
            (push (format "the journal holds %d queued inputs, expected 2"
                          (length queued))
                  failures))
          (unless (= 2 (length taken))
            (push (format "the journal holds %d taken inputs, expected 2"
                          (length taken))
                  failures))
          (unless (cl-find-if
                   (lambda (record)
                     (let ((frozen (plist-get record :frozen)))
                       (and frozen
                            (equal 1 (plist-get frozen :micro-run-depth))
                            (equal first-id
                                   (plist-get frozen :parent-input-id)))))
                   queued)
            (push "the continuation does not carry the frozen chain keys" failures))
          ;; The chain answered the person: the continuation run reached
          ;; the words of the fake model.
          (unless (cl-find-if
                   (lambda (record)
                     (and (equal "assistant-message" (plist-get record :type))
                          (string-match-p "the task is done"
                                          (or (plist-get record :payload) ""))))
                   records)
            (push "the person never read the answer of the continuation" failures))
          ;; The chain stopped: the fake model answers once more and an
          ;; unbounded chain would run for ever.  Two runs is what the
          ;; limit of this check's fake allows; the limit of the chain
          ;; itself is the unit suite's business.
          (unless (= 2 asks)
            (push (format "the fake model answered %d times, expected 2" asks)
                  failures))))
    (when-let* ((run (yeah-control-active-turn control)))
      (ignore-errors (yeah-turn-cancel run "the check is over")))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "handoff-continuation: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-handoff-continuation.el ends here
