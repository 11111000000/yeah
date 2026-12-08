;;; check-the-model-is-told-what-to-do-with-a-job-id.el --- the model is told what to do with a job id -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The tool `bash' answers with the id of the job it started, and the tools
;; `job-status' and `job-read' read that job.  A model that does not know
;; this waits for the job with the shell instead: the live run of
;; 2026-12-01 spent twelve calls on `sleep' and `tail' while a job of its
;; own was running, and it never called the tools of the job once.
;;
;; The system prompt tells the model what the id of a job is for.  The
;; prompt travels with every request, so the telling is in front of the
;; model before its first thought.
;;
;; Two things are checked here.
;;
;; 1. The system prompt of the interactive path names the tools of the job.
;; 2. The system prompt of the path of ACP names them too.
;; 3. Both name the tool that waits for the end of a job: a model that is
;;    told how to read a job but not how to wait for it reads the job with
;;    `sleep', and the live session of 2026-12-08 slept 940 seconds over a
;;    run that had finished green.
;;
;; No network is touched and no model is asked.
;;
;; Exit codes: 0 -- the model is told; 1 -- it is not.

;;; Code:

(require 'cl-lib)
(require 'yeah-acp)
(require 'yeah-product)

(defun yeah-check--failures ()
  "Return the ways in which the model is not told about the job."
  (let* ((root (make-temp-file "yeah-job" t))
         (product (yeah-product--system-prompt root))
         (acp (yeah-acp--session-system-prompt (list :cwd root)))
         (failures nil))
    (unless (string-match-p "job-status" product)
      (push "the system prompt of the interactive path does not name the tool of the status of a job"
            failures))
    (unless (string-match-p "job-read" product)
      (push "the system prompt of the interactive path does not name the tool that reads a job"
            failures))
    (unless (string-match-p "job-wait" product)
      (push "the system prompt of the interactive path does not name the tool that waits for a job"
            failures))
    (unless (string-match-p "job-status" acp)
      (push "the system prompt of the path of ACP does not name the tool of the status of a job"
            failures))
    (unless (string-match-p "job-read" acp)
      (push "the system prompt of the path of ACP does not name the tool that reads a job"
            failures))
    (unless (string-match-p "job-wait" acp)
      (push "the system prompt of the path of ACP does not name the tool that waits for a job"
            failures))
    (ignore-errors (delete-directory root t t))
    failures))

(let ((failures (yeah-check--failures)))
  (dolist (failure failures)
    (message "job: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-model-is-told-what-to-do-with-a-job-id.el ends here
