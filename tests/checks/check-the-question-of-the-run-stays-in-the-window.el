;;; check-the-question-of-the-run-stays-in-the-window.el --- the question of the run stays in the window -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The question of the person must reach the model in every request of the
;; run, and it must reach it even when the work of the run has filled the
;; window of the transcript.
;;
;; The live run of 2026-12-01 lost the question.  The person asked the agent
;; to analyse the session it had just run; the agent had read the question
;; and had answered in words that it would analyse the session; and then the
;; window of the transcript had filled with the results of the tools, the
;; question had fallen out of it, and the only carrier of a goal the model
;; could still see was the summary of the last compaction -- which carried
;; the goal of the run before it.  The agent answered with an analysis of
;; the project instead of an analysis of the session.
;;
;; Two things are checked here.
;;
;; 1. The window really overflows: the last request of the run carries fewer
;;    results of the tools than the run made.  Without this the check is
;;    empty -- a run that never fills the window keeps the question in it
;;    for free.
;; 2. Every request of the run after the first carries the question of the
;;    person, the one that opened the run.
;;
;; The model here is a FAKE: a transport that calls a tool that returns a
;; long text, again and again.  No network is touched and no tool runs.
;;
;; Exit codes: 0 -- the question of the run stayed in the window; 1 -- it did
;; not.

;;; Code:

(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defconst yeah-check--question
  "catalogue every widget of the warehouse of Bergen"
  "The question of the run of the check.  It is short and it is rare: the
window of the transcript is measured in characters, and a question that is
long is a question that is folded.")

(defconst yeah-check--probes 60
  "How many times the fake model calls the tool that returns a long text.
The window of the transcript holds about twenty of them, so the window
overflows and the oldest lines fall out of it.")

(defun yeah-check--long-text ()
  "Return a text that is long enough to fill a part of the window."
  (apply #'concat
         (mapcar (lambda (index)
                   (format "the widget %d of the warehouse is made of steel and weighs %d kilos; "
                           index (* 7 index)))
                 (number-sequence 1 12))))

(defun yeah-check--probe ()
  "Register the tool the fake model calls, and allow both of the tools.
The tool that ends the run is a built-in one of the kernel, and the
registry holds it already."
  (yeah-tools-reset-for-test)
  (yeah-perm-rules-reset-for-test)
  (yeah-tools-register
   (list :name "probe" :description "probe" :input nil
         :handler (lambda () (yeah-check--long-text))))
  (yeah-perm-rules-add (yeah-perm-rule-make "probe" "*" 'allow))
  (yeah-perm-rules-add (yeah-perm-rule-make "finish" "*" 'allow)))

(defun yeah-check--transport (record count)
  "Return a transport that calls the probe again and again.
RECORD is called with the prompt of every request of the model, and COUNT
is the cell that holds the number of the requests that were made.
The model ends the run with the tool that ends it.

The model of the check answers in words after every call, and the harness
nudges it into the next action; the nudge is a new request, and the new
request is the one that carries the window of the transcript."
  (lambda (prompt callback)
    (funcall record prompt)
    (setcdr count (1+ (cdr count)))
    (let ((number (cdr count)))
      (if (<= number yeah-check--probes)
          (funcall callback
                   (list 'tool-call
                         (list (list :name "probe") (list)
                               (lambda (_value)
                                 ;; The answer of the model comes in a tick
                                 ;; and not in the stack of the call of the
                                 ;; tool: forty rounds of an answer inside
                                 ;; an answer nest deeper than the Lisp
                                 ;; interpreter allows.
                                 (run-at-time
                                  0 nil
                                  (lambda ()
                                    (funcall callback
                                             "I'll look at the next widget.")))))))
        (funcall callback
                 (list 'tool-call
                       (list (list :name "finish")
                             (list "the catalogue is written")
                             (lambda (_value) nil))))))))

(defun yeah-check--wait (turn)
  "Wait until TURN is done, or thirty seconds pass."
  (let ((deadline (+ (float-time) 30)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(defun yeah-check--run ()
  "Run the turn and return the prompts of the requests of the model and the
number of the calls of the tools the run made."
  (let* ((root (make-temp-file "yeah-window" t))
         (session (yeah-session-open "window" root))
         (prompts nil)
         (count (cons 0 0)))
    (yeah-check--probe)
    (let ((turn (yeah-turn-run session yeah-check--question
                               (yeah-check--transport
                                (lambda (prompt) (push prompt prompts))
                                count)
                               nil 60000 2)))
      (yeah-check--wait turn)
      (unless (yeah-turn-done turn)
        (ignore-errors (yeah-turn--cancel turn "the check is over")))
      (ignore-errors (delete-directory root t t)))
    (list :prompts (nreverse prompts) :probes (1- (cdr count)))))

(defun yeah-check--count (text needle)
  "Return how many times NEEDLE is in TEXT."
  (let ((count 0)
        (at 0))
    (while (string-match (regexp-quote needle) text at)
      (setq count (1+ count)
            at (1+ (match-beginning 0))))
    count))

(defun yeah-check--failures (result)
  "Return the ways in which the run lost the question of the person."
  (let* ((prompts (plist-get result :prompts))
         (probes (plist-get result :probes))
         (newest (car (last prompts)))
         (rest (cdr prompts))
         (failures nil))
    (unless prompts
      (push "the model was asked nothing" failures))
    (unless (equal yeah-check--question (car prompts))
      (push (format "the first request of the run is %S, not the question itself"
                    (car prompts))
            failures))
    ;; The window must have overflowed, or the check proves nothing: a run
    ;; that keeps its work in the window keeps the question in it for free.
    (unless (< (yeah-check--count newest "[tool probe") probes)
      (push (format "the window of the run did not overflow: the last request carries %d results of the tools and the run made %d"
                    (yeah-check--count newest "[tool probe") probes)
            failures))
    (unless (> probes 25)
      (push (format "the run made %d calls of the tools: the window of the run could not overflow"
                    probes)
            failures))
    (dolist (prompt rest)
      (unless (string-match-p (regexp-quote yeah-check--question) prompt)
        (push (format "a request of the run does not carry the question of the person: %S"
                      (substring prompt 0 (min 200 (length prompt))))
              failures)))
    failures))

(let ((failures (yeah-check--failures (yeah-check--run))))
  (dolist (failure failures)
    (message "window: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-question-of-the-run-stays-in-the-window.el ends here
