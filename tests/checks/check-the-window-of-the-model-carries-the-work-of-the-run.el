;;; check-the-window-of-the-model-carries-the-work-of-the-run.el --- the window of the model -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The window of the model is the work of the run that reaches the model:
;; the harness asks the model in a fresh conversation every time, and the
;; transcript of the run is the only thing that carries the work of the run
;; into the next request.
;;
;; The window was twelve records of six hundred characters each, and a
;; reading was folded like a result of a command: a file of two thousand
;; characters arrived at the model as its first three hundred characters and
;; its last three hundred characters, and the middle of the file -- the part
;; the model was reading it for -- was gone.  A model that was told such a
;; window asked for the same file again, and the run paid for the same bytes
;; twice: the live run of 2026-11-30 read one file eight times, spent a third
;; of its calls on a check that had nothing to do with the question of the
;; person, and never finished the task.
;;
;; The window is now measured in characters and not in records, and the width
;; of the fold of a result follows the kind of the call that made it: a
;; reading is wide, a search is wider than a command, and the summary of a
;; compaction is folded and not cut, so that the model reads the goal and
;; the plan of the work that is left.
;;
;; Three things are checked here.
;;
;; 1. The middle of a reading reaches the model: a fold of six hundred
;;    characters loses it, and a file that the model cannot see the middle
;;    of is a file it reads again.
;; 2. The window carries the records of the run that fit into it and not a
;;    fixed number of them: a hundred small records are a hundred records of
;;    work, and the oldest of them is work too.
;; 3. The summary of the compaction reaches the model with its end: the end
;;    holds the plan of the work that is left, and a cut that keeps the
;;    beginning alone takes the plan away.
;;
;; The control of the claim is the window of the old subject: the reading
;; folded at six hundred characters, the window of seven thousand characters
;; and the summary cut at its beginning.  The check then fails by its own
;; assertions.
;;
;; The model here is a FAKE: a transport that keeps the prompt and answers
;; with the end of the work.  No network is touched and no model is called.
;;
;; Exit codes: 0 -- the window of the model carries the work of the run;
;; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-events)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defconst yeah-check--middle "THE MIDDLE OF THE FILE"
  "The text in the middle of the file the model reads.")

(defconst yeah-check--plan "THE PLAN OF THE WORK THAT IS LEFT"
  "The text at the end of the summary of the compaction.")

(defconst yeah-check--oldest "the result of the call 0"
  "The text of the oldest record of the run.")

(defconst yeah-check--records 100
  "How many records the run writes.
It is more than the twelve records of the old window, and the whole of them
fits into the window of the new one.")

(defconst yeah-check--reading-size 3000
  "How many characters the reading of the check holds.
It is longer than the six hundred characters of the old fold and shorter
than the four thousand of the new one.")

(defconst yeah-check--summary-size 6000
  "How many characters the summary of the compaction holds.
It is longer than the cut of the old subject, so that the plan of the work
that is left is in its end and not in its beginning.")

(defun yeah-check--reading ()
  "Return a reading of the check: a file with a text in its middle."
  (let ((head (format "%s\n" (make-string 1500 ?a)))
        (tail (format "\n%s" (make-string 1500 ?z))))
    (concat head yeah-check--middle tail)))

(defun yeah-check--summary ()
  "Return the summary of the compaction of the check.
The plan of the work that is left is at the end of it."
  (concat (format "%s\n" (make-string 5000 ?s))
          yeah-check--plan))

(defun yeah-check--session ()
  "Return a session whose projection holds a summary and many records.
The summary is the head of the projection, and the records that came after
it are the work of the run: a reading, and a hundred results of a call."
  (let* ((root (make-temp-file "yeah-window" t))
         (session (yeah-session-open "window" root)))
    (yeah-events-write session "tool-end" :tool "read" :kind "read" :ok t
                       :payload (yeah-check--reading))
    (dotimes (i yeah-check--records)
      (yeah-events-write session "tool-end" :tool "probe" :ok t
                         :payload (format "the result of the call %d" i)))
    (yeah-session-record-compaction
     session (list :cut-point 0 :summary (yeah-check--summary)))
    session))

(let* ((session (yeah-check--session))
       (prompts nil))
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
    (let ((turn (yeah-turn-run session "start" transport nil 60000 3)))
      (let ((deadline (+ (float-time) 5)))
        (while (and (not (yeah-turn-done turn))
                    (< (float-time) deadline))
          (accept-process-output nil 0.02)))))
  (let ((prompt (or (car prompts) "")))
    ;; 1. the middle of a reading reaches the model.
    (unless (string-match-p (regexp-quote yeah-check--middle) prompt)
      (message "the window of the model does not carry the middle of a reading: %s"
               (format "the prompt carries %d characters" (length prompt)))
      (kill-emacs 1))
    ;; 2. the window carries the records of the run that fit into it.
    (unless (string-match-p (regexp-quote yeah-check--oldest) prompt)
      (message "the window of the model does not carry the oldest record of the run: %s"
               (format "the prompt carries %d characters" (length prompt)))
      (kill-emacs 1))
    ;; 3. the summary reaches the model with its end.
    (unless (string-match-p (regexp-quote yeah-check--plan) prompt)
      (message "the window of the model does not carry the plan of the summary: %s"
               (format "the prompt carries %d characters" (length prompt)))
      (kill-emacs 1))))
  (kill-emacs 0))

;;; check-the-window-of-the-model-carries-the-work-of-the-run.el ends here
