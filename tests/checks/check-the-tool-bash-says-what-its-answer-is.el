;;; check-the-tool-bash-says-what-its-answer-is.el --- the tool bash says what its answer is -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The tool `bash' runs a command asynchronously and answers with the id of
;; the job it started.  The answer is a handle, and a handle without a name
;; is a handle the model does not use: the description of the tool says
;; what the answer is and which tools read it.
;;
;; One thing is checked here: the description of the tool `bash' names the
;; tools that read the job.
;;
;; No network is touched and no model is asked.
;;
;; Exit codes: 0 -- the tool says what its answer is; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-tools)

(defun yeah-check--failures ()
  "Return the ways in which the tool does not say what its answer is."
  (let* ((spec (yeah-tools-get "bash"))
         (description (and spec (plist-get spec :description)))
         (failures nil))
    (unless description
      (push "the registry holds no tool named bash"
            failures))
    (unless (and description (string-match-p "job-status" description))
      (push "the description of the tool bash does not name the tool of the status of a job"
            failures))
    (unless (and description (string-match-p "job-read" description))
      (push "the description of the tool bash does not name the tool that reads a job"
            failures))
    failures))

(let ((failures (yeah-check--failures)))
  (dolist (failure failures)
    (message "bash: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-tool-bash-says-what-its-answer-is.el ends here
