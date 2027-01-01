;;; check-an-empty-answer-names-its-budget.el --- a silent answer past the warning share is told to wrap up -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The live run of 2026-12-14 (session-2-828a19) burned its output budget
;; on thinking, met the refusal of the call at 46,427 tokens of 49,152,
;; answered the refusal by emptying a draft of a wave into the chat, went
;; silent -- and was nudged back into work: the nudge of a silence carries
;; the state of the work and asks the model to continue.  A model that
;; has no output left cannot continue: the nudge of a silence past the
;; warning share of the output budget must demand the wrap-up and name
;; the tokens and the budget.
;;
;; Two things are checked here.
;;
;; 1. A silence past the warning share is nudged with the wrap-up demand
;;    that names the tokens and the budget ("nearly spent", "of 49152").
;; 2. A silence under the warning share is still nudged with the state of
;;    the work: the wrap-up replaces the ordinary nudge only past the
;;    warning share.
;;
;; The checkpoints of the output budget are turned off here: since wave
;; i338 the kernel settles the handoff itself at the spent budget, and
;; the silence nudge this check reads belongs to the demand road that
;; stands when they are off.
;;
;; The model here is a FAKE: a transport whose model burns the output
;; tokens and answers with an empty message.  No network is touched.
;;
;; Exit codes: 0 -- the silence names its budget; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defun yeah-check--probe ()
  "Register the tool the fake model calls, and allow it."
  (yeah-tools-reset-for-test)
  (yeah-perm-rules-reset-for-test)
  (yeah-tools-register
   (list :name "probe" :description "probe" :input nil
         :handler (lambda () "tool output")))
  (yeah-perm-rules-add (yeah-perm-rule-make "probe" "*" 'allow))
  (yeah-perm-rules-add (yeah-perm-rule-make "finish" "*" 'allow)))

(defun yeah-check--wait (turn)
  "Wait until TURN is done, or ten seconds pass."
  (let ((deadline (+ (float-time) 10)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(defun yeah-check--silent-provider (budget rounds &optional usage)
  "Return a transport whose model burns BUDGET output tokens and goes silent.
The first answer of each round reports the usage of a model that thought
through its tokens and then said nothing; after ROUNDS rounds the model
calls `finish', so the run ends and the check can read its journal."
  (let ((count 0))
    (lambda (_prompt callback)
      (setq count (1+ count))
      (if (> count rounds)
          (funcall callback
                   (list 'tool-call
                         (list (list :name "finish") (list "the work is done")
                               (lambda (_value) nil))))
        (funcall callback
                 (list 'tool-call
                       (list (list :name "probe") (list)
                             (lambda (_value)
                               (funcall callback ""
                                        (list :yeah-usage
                                              (list :input 100 :output (or usage budget))))))))))))

(defun yeah-check--run (name budget rounds &optional usage)
  "Run TURN with a silent provider under session NAME.
BUDGET is the budget of the output tokens of the run; the fake model
reports it as spent in every round.  ROUNDS bounds the rounds of the
fake model before it finishes.  Return the turn and its records."
  (let* ((root (make-temp-file "yeah-silent" t))
         (session (yeah-session-open name root))
         (yeah-turn-output-checkpoint-at 0))
    (yeah-check--probe)
    (let ((turn (yeah-turn-run session "start"
                               (yeah-check--silent-provider budget rounds usage)
                               nil budget nil nil nil nil nil nil nil nil nil nil
                               usage)))
      (yeah-check--wait turn)
      (let ((result (list :turn turn :records (yeah-session-records session))))
        (ignore-errors (delete-directory root t t))
        result))))

(defun yeah-check--nudges (records)
  "Return the records of the nudges of RECORDS."
  (cl-remove-if-not (lambda (record)
                      (equal "nudge" (plist-get record :type)))
                    records))

(defun yeah-check--failures ()
  "Return the ways the silence failed to name its budget.
The first run spends the whole budget and goes silent: its nudge must
carry the wrap-up demand and the numbers.  The second run spends a
quarter of the budget: its nudge must stay the ordinary one."
  (let* ((warned (yeah-check--run "warned" 400 2 400))
         (warned-nudges (yeah-check--nudges (plist-get warned :records)))
         (warned-budget (cl-find-if
                         (lambda (record)
                           (string-match-p
                            "The budget of the output tokens of this run is spent"
                            (format "%s" (or (plist-get record :payload) ""))))
                         warned-nudges))
         (warned-text (format "%s" (or (plist-get warned-budget :payload) "")))
         (calm (yeah-check--run "calm" 400 1 100))
         (calm-nudges (yeah-check--nudges (plist-get calm :records)))
         (calm-text (mapconcat (lambda (record)
                                 (format "%s" (or (plist-get record :payload) "")))
                               calm-nudges " "))
         (failures nil))
    (unless warned-budget
      (push "the spent-budget refusal did not write its own nudge" failures))
    (unless (and (string-match-p "is spent" warned-text)
                 (string-match-p "of 400" warned-text))
      (push (format "the nudge of a silence past the warning share does not name the budget: %S"
                    warned-text)
            failures))
    (unless (string-match-p "call `finish' now" warned-text)
      (push (format "the nudge of a silence past the warning share does not demand the wrap-up: %S"
                    warned-text)
            failures))
    (unless (string-match-p "call `handoff'" warned-text)
      (push (format "the nudge of a silence past the warning share does not name the handoff road of an unfinished task: %S"
                    warned-text)
            failures))
    (unless (string-match-p "the text of your message" warned-text)
      (push (format "the nudge of a silence past the warning share does not name the message channel: %S"
                    warned-text)
            failures))
    (unless (and (not (string-match-p "nearly spent" calm-text))
                 (string-match-p "you have said nothing" calm-text))
      (push (format "the nudge of a silence under the warning share is not the ordinary one: %S"
                    calm-text)
            failures))
    failures))

(let ((failures (yeah-check--failures)))
  (dolist (failure failures)
    (message "silent-budget: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-an-empty-answer-names-its-budget.el ends here
