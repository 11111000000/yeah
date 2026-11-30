;;; check-the-summary-of-a-compaction-does-not-grow.el --- the summary stops growing -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The compaction of a long run writes a summary of the work, and the next
;; compaction reads that summary: the summary is the head of the projection
;; of the session, and the summarizer of the next compaction is asked about
;; the records that come before the cut.
;;
;; The summary was read whole, and the summary that the next compaction
;; wrote carried the summary before it: the summaries of a run grew without
;; bound.  The live run of 2026-11-30 measured it -- four summaries in
;; thirty-five minutes, and each of them longer than the one before it:
;; 9 996, 12 639, 13 455 and 16 949 characters -- and every one of them was
;; a model call whose prompt grew with the run.
;;
;; The summary is now a fold like every other record: the summarizer reads
;; the beginning of the summary before it and the end of it, and the middle
;; of it is out.  The beginning holds the goal of the work and the end holds
;; the plan of the work that is left, and the summary of the next compaction
;; stops growing.
;;
;; Two things are checked here.
;;
;; 1. The summarizer reads the beginning of the summary before it.
;; 2. The summarizer reads the end of the summary before it -- the plan of
;;    the work that is left.
;; 3. The summarizer does not read the middle of the summary before it: the
;;    summary that the next compaction writes does not carry it whole.
;;
;; The control of the claim takes the fold of the summary away: the
;; summarizer reads the summary whole again, and the check then fails by its
;; own assertion.
;;
;; The model here is a FAKE: a transport that keeps the prompt and answers
;; with a summary.  No network is touched and no model is called.
;;
;; Exit codes: 0 -- the summary of a compaction does not grow; 1 -- it does.

;;; Code:

(require 'cl-lib)
(require 'yeah-compact)
(require 'yeah-context)
(require 'yeah-events)
(require 'yeah-session)

(defconst yeah-check--head "THE GOAL OF THE WORK"
  "The text at the beginning of the summary of the compaction.")

(defconst yeah-check--middle "THE MIDDLE OF THE SUMMARY"
  "The text in the middle of the summary of the compaction.")

(defconst yeah-check--tail "THE PLAN OF THE WORK THAT IS LEFT"
  "The text at the end of the summary of the compaction.")

(defconst yeah-check--summary-size 5000
  "How many characters the summary of the compaction holds.
It is longer than the limit of the fold, so that the fold keeps its
beginning and its end and leaves its middle out.")

(defun yeah-check--summary ()
  "Return the summary of the compaction of the check.
The goal of the work is at its beginning and the plan of the work that is
left is at its end."
  (concat yeah-check--head "\n"
          (make-string 2000 ?m) "\n"
          yeah-check--middle "\n"
          (make-string 2000 ?m) "\n"
          yeah-check--tail))

(defun yeah-check--prompt ()
  "Return the prompt of the compaction of a session that holds a summary.
The session holds the work of the run and the summary of the compaction that
was made of it, and the compaction of the check asks about the records that
come before the cut -- the summary among them."
  (let* ((root (make-temp-file "yeah-summary" t))
         (session (yeah-session-open "summary" root))
         (prompts (cons nil nil))
         (summary nil))
    (dotimes (i 5)
      (yeah-events-write session "tool-end" :tool "probe" :ok t
                         :payload (format "the result of the call %d" i)))
    (yeah-session-record-compaction
     session (list :cut-point 0 :summary (yeah-check--summary)))
    ;; The cut falls after the summary of the compaction, so that the
    ;; summarizer is asked about the summary itself.
    (let* ((head (car (yeah-session-project session)))
           (target (1+ (length (yeah-context-record-text head)))))
      (yeah-compact-run-async
       session target
       (lambda (prompt callback)
         (setcdr prompts (cons prompt (cdr prompts)))
         (funcall callback "the summary of the work so far"))
       (lambda (result _info)
         (setq summary (plist-get result :summary)))))
    (let ((prompt (or (car (cdr prompts)) "")))
      (ignore-errors (delete-directory root t t))
      prompt)))

(let ((prompt (yeah-check--prompt)))
  ;; 1. the beginning of the summary before it reaches the summarizer.
  (unless (string-match-p (regexp-quote yeah-check--head) prompt)
    (message "the summarizer does not read the goal of the work: %s"
             (format "the prompt carries %d characters" (length prompt)))
    (kill-emacs 1))
  ;; 2. the end of the summary before it reaches the summarizer.
  (unless (string-match-p (regexp-quote yeah-check--tail) prompt)
    (message "the summarizer does not read the plan of the work: %s"
             (format "the prompt carries %d characters" (length prompt)))
    (kill-emacs 1))
  ;; 3. the middle of the summary before it does not reach the summarizer.
  (when (string-match-p (regexp-quote yeah-check--middle) prompt)
    (message "the summarizer reads the whole summary before it: %s"
             (format "the prompt carries %d characters" (length prompt)))
    (kill-emacs 1))
  (kill-emacs 0))

;;; check-the-summary-of-a-compaction-does-not-grow.el ends here
