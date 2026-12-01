;;; check-the-nudge-carries-the-work-of-the-last-calls.el --- the state of the work -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The nudge that follows a silence of the model carries the state of the
;; work: the tools the run called and what they returned.  The state of the
;; work is the work of the last calls: the three results that came last,
;; and not the three that came first.
;;
;; The state that the nudge carried on 2026-12-01 was the state of the
;; first minute of a run of eighteen minutes: the list of the results is
;; built from the newest to the oldest, and the rule that keeps three of
;; them kept the three that came first.  A model that is told where the
;; work stood seventeen minutes ago cannot tell where the work stands.
;;
;; The check plays a run that calls one tool six times and then goes
;; silent: the nudge carries the results of the fourth, of the fifth and of
;; the sixth call, and it carries neither the result of the first nor the
;; result of the third.
;;
;; The control of the claim takes the state of the work back to the three
;; results that came first, and the check then fails by its own
;; assertion.
;;
;; The model here is a FAKE: a transport that plays the shape of a run.
;; No network is touched and no model is called.
;;
;; Exit codes: 0 -- the nudge carries the work of the last calls; 1 -- it
;; does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-result)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defconst yeah-check--calls 6
  "How many times the run calls the tool before it goes silent.
There are more calls than the state of the work keeps, so the state of the
work and the whole of the work are not the same.")

(defun yeah-check--probe (counter)
  "Register the tool the fake model calls, and allow it.
The tool answers with a result that counts the calls, so that the nudge
tells which of the calls it carries."
  (yeah-tools-reset-for-test)
  (yeah-perm-rules-reset-for-test)
  (yeah-tools-register
   (list :name "probe" :description "probe" :input nil
         :handler (lambda ()
                    (setq counter (1+ counter))
                    (yeah-result-ok (format "the result %d" counter) nil t))))
  (yeah-perm-rules-add (yeah-perm-rule-make "probe" "*" 'allow)))

(defun yeah-check--answer-of (remaining callback)
  "Return the answer of the model while REMAINING calls of the tool are left.
The silence comes after the last call: the run of the model that goes
silent is the run whose nudge carries the state of the work.  CALLBACK is
the answer of the run, and the call after the call is answered with it."
  (if (<= remaining 0)
      ""
    (list 'tool-call
          (list (list :name "probe") (list)
                (lambda (_value)
                  (funcall callback
                           (yeah-check--answer-of (1- remaining) callback)))))))

(defun yeah-check--transport ()
  "Return the transport of the run of the model of the check."
  (lambda (_prompt callback)
    (funcall callback (yeah-check--answer-of yeah-check--calls callback))))

(defun yeah-check--nudge ()
  "Return the nudge that the run of a model that goes silent writes."
  (let* ((counter 0)
         (root (make-temp-file "yeah-work-state" t))
         (session (yeah-session-open "work-state" root))
         (nudges nil))
    (yeah-check--probe counter)
    (unwind-protect
        (progn
          (yeah-turn-run
           session "state"
           (yeah-check--transport)
           nil 60000 1)
          (dolist (record (yeah-session-records session))
            (when (equal "nudge" (plist-get record :type))
              (push (plist-get record :payload) nudges)))
          (car (nreverse nudges)))
      (ignore-errors (delete-directory root t t)))))

(let ((failures nil)
      (nudge (yeah-check--nudge)))
  (unless nudge
    (push "the run of a model that goes silent wrote no nudge" failures))
  (dolist (result (list "the result 6" "the result 5" "the result 4"))
    (when (and nudge (not (string-match-p result nudge)))
      (push (format "the nudge does not carry %s: %s" result nudge) failures)))
  (dolist (result (list "the result 3" "the result 2" "the result 1"))
    (when (and nudge (string-match-p result nudge))
      (push (format "the nudge carries %s: %s" result nudge) failures)))
  (dolist (failure failures)
    (message "state: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-nudge-carries-the-work-of-the-last-calls.el ends here
