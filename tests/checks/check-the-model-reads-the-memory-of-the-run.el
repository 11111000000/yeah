;;; check-the-model-reads-the-memory-of-the-run.el --- canary for the transcript -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The compaction of the context wrote a summary of the work of the run, and
;; the summary stayed in the journal: the transcript of the run read the last
;; twelve records of the journal, and the summary left the window as soon as
;; the run called a dozen more tools.  The summary was then a record of the
;; journal that nobody read, and a long run forgot everything it had learned
;; while the journal kept it.
;;
;; The check asserts one thing: the model reads the summary of the run even
;; after the run has written more records than the transcript carries.  The
;; prompt the model receives is the proof: it is the transcript of the run
;; before the question of the person.
;;
;; The verdict is decided by construction: the control of the claim takes the
;; projection away -- the transcript reads the journal again -- and the
;; check then fails by its own assertion, because the summary is not in the
;; prompt.
;;
;; Exit codes: 0 -- the model reads the memory of the run; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-events)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defconst yeah-check--summary "THE MEMORY OF THE RUN"
  "The summary that the compaction of the check writes.")

(defconst yeah-check--calls 20
  "How many records the run writes after the summary.
It is more than the transcript of the run carries, so the summary leaves the
window of the records if the transcript reads the journal and not the
projection.")

(defun yeah-check--session ()
  "Return a session whose projection holds a summary and many records.
The summary is the head of the projection, and the records that came after
it are more than the transcript of the run carries."
  (let* ((root (make-temp-file "yeah-memory" t))
         (session (yeah-session-open "memory" root)))
    ;; The work of the run, and the summary that holds it.
    (dotimes (i yeah-check--calls)
      (yeah-events-write session "tool-end" :tool "probe" :ok t
                         :payload (format "the result of the call %d" i)))
    (yeah-session-record-compaction
     session (list :cut-point yeah-check--calls :summary yeah-check--summary))
    ;; The work that came after the summary.
    (dotimes (i yeah-check--calls)
      (yeah-events-write session "tool-end" :tool "probe" :ok t
                         :payload (format "the later result %d" i)))
    session))

(let* ((session (yeah-check--session))
       (prompts nil)
       (turn nil))
  (yeah-tools-reset-for-test)
  (yeah-perm-rules-reset-for-test)
  (yeah-tools-register
   (list :name "probe" :description "probe" :input nil
         :handler (lambda () "the probe ran")))
  (yeah-perm-rules-add (yeah-perm-rule-make "probe" "*" 'allow))
  (let ((transport
         (lambda (prompt callback)
           (setq prompts (cons prompt prompts))
           (funcall callback
                    (list 'tool-call
                          (list (list :name "finish") (list "the work is done")
                                (lambda (_answer) nil)))))))
    (setq turn (yeah-turn-run session "start" transport nil 60000 3))
    (let ((deadline (+ (float-time) 5)))
      (while (and (not (yeah-turn-done turn)) (< (float-time) deadline))
        (accept-process-output nil 0.02))))
  (unless (and prompts
               (string-match-p (regexp-quote yeah-check--summary) (car prompts)))
    (message "the model does not read the memory of the run: %s"
             (if prompts
                 (format "the prompt carries %d characters and not the summary"
                         (length (car prompts)))
               "the model was not asked"))
    (kill-emacs 1))
  (kill-emacs 0))

;;; check-the-model-reads-the-memory-of-the-run.el ends here
