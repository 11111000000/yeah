;;; check-run-status-agrees-with-the-journal.el --- the cost a run names is the cost its journal holds -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The live turn of 2026-12-08 14:19 found a contradiction in its own
;; numbers and wrote it down as an open question: the tool `run-status'
;; answered "1 request" while the journal of the session held nine
;; records of usage.  A run whose tool says one number while its journal
;; says another teaches the model that its own numbers lie.
;;
;; The facts of a run are read from the journal now: a settled request
;; is the `usage' record it wrote, and the tokens are the sums of the
;; same records.  This check runs a turn whose asks outnumber its
;; settled requests (a request the provider dropped is retried) and
;; compares every number of `run-status' with the number the journal
;; holds.
;;
;; The model here is a FAKE: a provider that drops two requests -- the
;; retries the drop costs are asks of the run, and the settled requests
;; they produce are fewer than the asks.  No network is touched.
;;
;; Exit codes: 0 -- the numbers agree; 1 -- they do not.

;;; Code:

(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-run-context)
(require 'yeah-run-status)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defun yeah-check--fail (ok message)
  "Return MESSAGE when OK is nil, and nil when OK holds."
  (unless ok
    message))

(defun yeah-check--probe ()
  "Register the tool the fake model calls, and allow it."
  (yeah-tools-reset-for-test)
  (yeah-perm-rules-reset-for-test)
  (yeah-tools-register
   (list :name "probe" :description "probe" :input nil
         :handler (lambda () "the output of the probe")))
  (yeah-perm-rules-add (yeah-perm-rule-make "probe" "*" 'allow)))

(defun yeah-check--play (script cell callback)
  "Play the next action of SCRIPT into CALLBACK.
CELL holds the place of the script.  `drop' is a request the provider
dropped; the action that ends the script is the call of `finish'."
  (let* ((index (aref cell 0))
         (action (if (< index (length script)) (nth index script) 'finish)))
    (aset cell 0 (1+ index))
    (pcase action
      ('drop
       (funcall callback
                (cons 'error "Curl failed with exit code 28")
                (list :error "Curl failed with exit code 28")))
      ('tool
       ;; The provider reported the tokens of the request beside the
       ;; answer itself: the usage record is the only thing the journal
       ;; counts as a settled request, and the numbers of one response
       ;; are written once.
       (funcall callback
                (list 'tool-call
                      (list (list :name "probe") (list)
                            (lambda (_value)
                              (yeah-check--play script cell callback))))
                (list :yeah-usage (list :input 100 :output 20))))
      (_
       (funcall callback
                (list 'tool-call
                      (list (list :name "finish")
                            (list "the work is done")
                            (lambda (_answer) nil)))
                (list :yeah-usage (list :input 50 :output 10)))))))

(defun yeah-check--transport (script record)
  "Return a transport that plays SCRIPT, and that tells RECORD every prompt."
  (let ((cell (vector 0)))
    (lambda (prompt callback)
      (funcall record prompt)
      (yeah-check--play script cell callback))))

(defun yeah-check--wait (turn)
  "Wait until TURN is done, or ten seconds pass."
  (let ((deadline (+ (float-time) 10)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(let* ((failures nil)
       (root (make-temp-file "yeah-run-status" t))
       (session (yeah-session-open "run-status" root))
       (prompts nil)
       (yeah-turn-retry-delays '(0.2 0.3))
       (turn (progn
               (yeah-check--probe)
               (yeah-turn-run session "start"
                              (yeah-check--transport
                               '(tool drop drop)
                               (lambda (prompt) (push prompt prompts)))
                              nil 60000 3 nil nil nil nil nil))))
  (yeah-check--wait turn)
  (let* ((records (yeah-session-records session))
         (usage (cl-remove-if-not
                 (lambda (record)
                   (and (equal "usage" (plist-get record :type))
                        (equal (yeah-turn-id turn)
                               (plist-get record :run_id))))
                 records))
         (input (apply #'+ (mapcar (lambda (r) (or (plist-get r :input) 0))
                                   usage)))
         (output (apply #'+ (mapcar (lambda (r) (or (plist-get r :output) 0))
                                    usage)))
         (text (let ((yeah-run-context--facts (yeah-turn--facts turn)))
                 (yeah-run-status--text (yeah-run-context-facts)))))
    ;; the asks of the run are three and the settled requests are two:
    ;; a number that counts the asks is a number the journal contradicts
    (unless (= 2 (length usage))
      (push (format "the scenario settled %d requests, not two" (length usage))
            failures))
    (unless (string-match-p "2 requests to the provider" text)
      (push (format "run-status does not name the settled requests: %S" text)
            failures))
    (unless (string-match-p
            (regexp-quote
             (format "Tokens the provider reported: %d in, %d out" input output))
            text)
      (push (format "run-status does not name the tokens the journal holds: %S"
                    text)
            failures)))
  (ignore-errors (delete-directory root t))
  (dolist (failure failures)
    (message "run-status: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-run-status-agrees-with-the-journal.el ends here
