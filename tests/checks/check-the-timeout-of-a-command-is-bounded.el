;;; check-the-timeout-of-a-command-is-bounded.el --- the timeout of a command is bounded -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The tool `bash' declares a bound of fifteen minutes and promises it in
;; its description: "The command may live for at most 900 seconds".  The
;; code did not keep that promise: a model that asked for a timeout of
;; thirty minutes got one, and the process outlived the call that asked for
;; it.  The live measurement of 2026-12-01 lost a run to a pilot of thirty
;; minutes that the tool had promised to cut at two.
;;
;; The bound of the life of a job and the bound of the wait of the call are
;; two things, and the wave of the handle made them two: the life of a job
;; is what the model asks for (at most fifteen minutes), and the call waits
;; for the job for at most two minutes -- a job that outlives the wait is
;; answered with its handle and lives on, and the run that started it
;; cancels it when the run ends.
;;
;; Two things are checked here.
;;
;; 1. A timeout that is longer than the bound of the tool is refused.
;; 2. A timeout that is within the bound is taken.
;;
;; No process runs: the tool is refused before the process starts.
;;
;; Exit codes: 0 -- the bound of the tool holds; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-process)

(defconst yeah-check--bound 900
  "The bound of the life of a job, in seconds.")

(defconst yeah-check--over-bound 1800
  "A timeout that is longer than the bound of the tool, in seconds.")

(defun yeah-check--refusal (timeout)
  "Return the refusal of the tool for a command with TIMEOUT, or nil."
  (condition-case err
      (progn (yeah-process-bash (list "sleep 1" timeout) (lambda (_v) nil))
             nil)
    (error (format "%S" err))))

(defun yeah-check--failures ()
  "Return the ways in which the bound of the tool does not hold."
  (let ((failures nil))
    (let ((refusal (yeah-check--refusal yeah-check--over-bound)))
      (unless refusal
        (push "the tool took a timeout of thirty minutes: the bound of the tool does not hold"
              failures))
      (when (and refusal (not (string-match-p "must not be longer" refusal)))
        (push (format "the refusal does not say that the timeout is too long: %s" refusal)
              failures)))
    (when (yeah-check--refusal yeah-check--bound)
      (push "the tool refused a timeout that is within its bound"
            failures))
    failures))

(let ((failures (yeah-check--failures)))
  (dolist (failure failures)
    (message "timeout: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-timeout-of-a-command-is-bounded.el ends here
