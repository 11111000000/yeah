;;; check-an-answer-without-tools-ends-the-run.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; A greeting answered as text took three requests and two nudges: the
;; live sessions of 2026-12-19 answered «hi» and «привет» that way,
;; and the supervision demanded the `finish' ritual over work that
;; needed no tools.  A liveness check answered with one word took
;; three turns of the same road (session-2-e97ee3, 57,450 input
;; tokens for «жив»).
;;
;; An answer of substance from a run that never called a tool is the
;; answer: the run completes on the first ask, the message is
;; delivered, and no nudge is spent.  A model that announces its next
;; step still meets the nudge -- the plan is not an answer -- and a
;; model that called tools still owes the ritual for the words it
;; reports over them.
;;
;; The model here is a FAKE: a transport that answers the greeting as
;; text and never calls a tool.  No network is touched.  The wait of
;; the check is bounded.
;;
;; Exit codes: 0 -- the answer without tools ends the run; 1 -- it
;; does not; 2 -- the tree is not where we think.

;;; Code:

(require 'cl-lib)
(require 'yeah-session)
(require 'yeah-turn)

(defconst yeah-check-notools--wait-limit 15
  "Seconds the check waits for the run to end.")

(defconst yeah-check-notools--answer
  "Привет! Я — Yeah, работаю внутри Emacs. Чем могу помочь?"
  "The answer the fake model gives: words of substance, no tools.")

(defvar yeah-check-notools--asks 0
  "The number of asks the fake transport of this check has seen.
A defvar, not a closed-over parameter: the counter must survive the
re-entrant ask of a nudge and answer the check after the run.")

(defun yeah-check-notools--transport (_prompt callback)
  "Transport that answers the greeting as text and never calls a tool.
Every ask gets the same answer: a model that has nothing to call says
the same words again, and the run of the old road nudged it three
times for them."
  (setq yeah-check-notools--asks (1+ yeah-check-notools--asks))
  (funcall callback yeah-check-notools--answer
           (list :yeah-model "fake")))

(defun yeah-check-notools--wait (turn)
  "Wait until TURN is done, or the limit of the check passes."
  (let ((deadline (+ (float-time) yeah-check-notools--wait-limit)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))
    (yeah-turn-done turn)))

(condition-case err
    (let* ((root (make-temp-file "yeah-notools" t))
           (session (yeah-session-open "notools" root))
           (failures nil)
           (turn nil)
           (records nil))
      (unless (locate-library "yeah-turn")
        (kill-emacs 2))
      (setq yeah-check-notools--asks 0)
      (setq turn (yeah-turn-run session "привет"
                                #'yeah-check-notools--transport))
      (unless (yeah-check-notools--wait turn)
        (push "the run did not end inside the bound of the check" failures))
      (setq records (yeah-session-records session))
      (let ((nudges (cl-count-if
                     (lambda (record)
                       (equal "nudge" (plist-get record :type)))
                     records))
            (messages (cl-remove-if-not
                       (lambda (record)
                         (and (equal "assistant-message"
                                     (plist-get record :type))
                              (equal yeah-check-notools--answer
                                     (plist-get record :payload))))
                       records)))
        (unless (= yeah-check-notools--asks 1)
          (push (format "the run asked the model %d times, not once"
                        yeah-check-notools--asks)
                failures))
        (unless (= nudges 0)
          (push (format "the run spent %d nudges on an answer without tools"
                        nudges)
                failures))
        (unless (eq 'completed (yeah-turn-state turn))
          (push (format "the run ended %S, not completed"
                        (yeah-turn-state turn))
                failures))
        (unless messages
          (push "the answer of the model never reached the journal as a message"
                failures)))
      (dolist (failure failures)
        (message "FAIL: %s" failure))
      (ignore-errors (delete-directory root t))
      (kill-emacs (if failures 1 0)))
  (error
   (message "check-an-answer-without-tools-ends-the-run: %S" err)
   (kill-emacs 1)))

;;; check-an-answer-without-tools-ends-the-run.el ends here
