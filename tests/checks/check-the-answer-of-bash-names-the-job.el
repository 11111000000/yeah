;;; check-the-answer-of-bash-names-the-job.el --- the answer of bash names its job -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The tool `bash' answers with the id of the job it started, and the system
;; prompt tells the model to read that job with `job-status' and `job-read'.
;; The live run of 2026-12-01 showed what a promise that is not kept costs:
;; the model called `job-status' with the id "none" and read the answer
;; "unknown job: none", it started a gate of its own with `nohup', and it
;; read the log of that gate thirty times -- one call per question, and the
;; answer of the call it made was an empty text with the state "ok".
;;
;; The check plays three shapes.
;;
;; 1. A command that wrote nothing is answered with the id of its job and
;;    the state of the job, and the text the model reads is not empty.
;; 2. A command that outlives the wait of the call is answered with the
;;    handle of the job; the job lives on; and the id in the answer is an id
;;    the tools of the job accept.
;; 3. A job does not outlive the run that started it: the run cancels its
;;    jobs when the run ends.
;;
;; No network is touched and no model is asked.
;;
;; Exit codes: 0 -- the answer names the job; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-process)
(require 'yeah-result)
(require 'yeah-turn)

(defconst yeah-check--wait 6
  "How many seconds the check waits for a shape to arrive.")

(defun yeah-check--wait-for (predicate)
  "Pump the process and the timer events until PREDICATE is true.
Return the value of the predicate."
  (let ((deadline (+ (float-time) yeah-check--wait)))
    (while (and (not (funcall predicate)) (< (float-time) deadline))
      (accept-process-output nil 0.02))
    (funcall predicate)))

(defun yeah-check--text-of (result)
  "Return the text the model reads of RESULT."
  (yeah-result-model-text result))

(defun yeah-check--note-of (result)
  "Return the note RESULT carries for the model, or the empty string."
  (or (plist-get result :note) ""))

(defun yeah-check--id-in (text)
  "Return the id of the job named in TEXT, or nil when it names none."
  (and (string-match "job-[0-9]+" text)
       (match-string 0 text)))

(defun yeah-check--failures-of-a-quiet-command (failures)
  "Return FAILURES with the ways a quiet command is answered wrongly."
  (let ((result nil))
    (yeah-process-bash '("true" 5)
                       (lambda (value) (setq result value)))
    (yeah-check--wait-for (lambda () result))
    (if (null result)
        (push "the call of a command that wrote nothing was not answered"
              failures)
      (let ((text (yeah-check--text-of result)))
        (unless (yeah-check--id-in text)
          (push "the answer of a command that wrote nothing does not name the job"
                failures))
        (unless (> (length text) 0)
          (push "the answer of a command that wrote nothing is empty"
                failures))
        (let ((id (yeah-check--id-in text)))
          (when id
            (unless (condition-case nil
                        (yeah-process-job-status id)
                      (error nil))
              (push "the id the model was given is not an id the tools of the job accept"
                    failures))))))
    failures))

(defun yeah-check--failures-of-a-long-command (failures)
  "Return FAILURES with the ways a command that outlives the call fails."
  (let* ((yeah-process--call-wait 1)
         (result nil)
         (id nil))
    (yeah-process-bash '("sleep 30" 60)
                       (lambda (value) (setq result value)))
    (yeah-check--wait-for (lambda () result))
    (if (null result)
        (push "the call of a command that outlives the wait was not answered"
              failures)
      (let* ((text (yeah-check--text-of result))
             (note (yeah-check--note-of result)))
        (unless (string-match-p "still running" note)
          (push "the answer of a command that outlives the wait does not say that its job is still running"
                failures))
        (setq id (yeah-check--id-in note))
        (unless id
          (push "the answer of a command that outlives the wait does not name the job"
                failures))
        (when id
          (let ((status (condition-case nil
                            (yeah-process-job-status id)
                          (error nil))))
            (unless status
              (push "the id the model was given is not an id the tools of the job accept"
                    failures))
            (unless (and status
                         (string-match-p "still running"
                                         (yeah-check--note-of status)))
              (push "the status of a job that is still running does not say that it is still running"
                    failures))
            (unless (and status (gethash id yeah-process--jobs))
              (push "the job of a command that outlives the call does not live on"
                    failures))))))
    (when id
      (ignore-errors (yeah-process-job-cancel id)))
    failures))

(defun yeah-check--failures-of-a-finished-run (failures)
  "Return FAILURES with the ways a job outlives the run that started it."
  (let* ((run-id "run-of-the-check")
         (turn (yeah-turn--make))
         (id nil))
    (setf (yeah-turn-id turn) run-id)
    (let ((yeah-process--current-run-id run-id)
          (result nil))
      (setq id (yeah-process-bash '("sleep 30" 60)
                                 (lambda (value) (setq result value))))
      (unless (and id (gethash id yeah-process--jobs))
        (push "the call of a command did not start a job"
              failures)))
    (when id
      (yeah-turn--mark-done turn)
      (let ((job (gethash id yeah-process--jobs)))
        (unless (yeah-process--job-settled job)
          (push "a job of the run outlives the run"
                failures))
        (unless (equal "cancelled" (yeah-process--job-status job))
          (push (format "the job of a finished run is %s, not cancelled"
                        (yeah-process--job-status job))
                failures))))
    failures))

(defun yeah-check--failures ()
  "Return the ways in which the answer of bash does not name its job."
  (let ((yeah-process--jobs (make-hash-table :test 'equal))
        (yeah-process--next-id 0)
        (failures nil))
    (unwind-protect
        (progn
          (setq failures (yeah-check--failures-of-a-quiet-command failures))
          (setq failures (yeah-check--failures-of-a-long-command failures))
          (setq failures (yeah-check--failures-of-a-finished-run failures)))
      (maphash
       (lambda (_id job)
         (unless (yeah-process--job-settled job)
           (yeah-process--settle job "cancelled" nil nil t)))
       yeah-process--jobs))
    failures))

(let ((failures (yeah-check--failures)))
  (dolist (failure failures)
    (message "bash: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-answer-of-bash-names-the-job.el ends here
