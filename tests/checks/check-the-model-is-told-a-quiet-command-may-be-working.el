;;; check-the-model-is-told-a-quiet-command-may-be-working.el --- the telling of the quiet stretch -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The trap of 11.25 of ELISP_BEST_PRACTICES.md bit the fixed-point
;; session itself: the first live run of wave i24 gave `mathc run' an
;; idle bound of 120 seconds, and the method was stopped in its
;; quietest check -- the compatibility check of every supported Emacs
;; is quiet for 141 seconds while it works.  A model that is not told
;; that a quiet command may still be working buys the trap with its
;; own argument.
;;
;; Three things are checked here.
;;
;; 1. The system prompt of the interactive path names the quiet
;;    stretch and the idle bound.
;; 2. The system prompt of the path of ACP names them too.
;; 3. The description of the bash tool -- the description that travels
;;    with every call a model can make -- names them as well.
;;
;; No network is touched and no model is asked.
;;
;; Exit codes: 0 -- the model is told; 1 -- it is not.

;;; Code:

(require 'cl-lib)
(require 'yeah-acp)
(require 'yeah-process)
(require 'yeah-product)

(defun yeah-check--quiet-failures ()
  "Return the ways in which the model is not told about the quiet stretch."
  (let* ((root (make-temp-file "yeah-quiet" t))
         (product (yeah-product--system-prompt root))
         (acp (yeah-acp--session-system-prompt (list :cwd root)))
         (bash (cl-find "bash" (yeah-process-tools)
                        :key (lambda (spec) (plist-get spec :name))
                        :test #'equal))
         (bash-description (and bash (plist-get bash :description)))
         (failures nil))
    (dolist (prompt `(("interactive" . ,product) ("ACP" . ,acp)))
      (let ((name (car prompt))
            (text (cdr prompt)))
        (unless (and (stringp text) (string-match-p "quiet" text))
          (push (format "the system prompt of the %s path does not say that a command may stay quiet"
                        name)
                failures))
        (unless (and (stringp text) (string-match-p "idle bound" text))
          (push (format "the system prompt of the %s path does not name the idle bound"
                        name)
                failures))))
    (unless (and (stringp bash-description)
                 (string-match-p "quiet" bash-description)
                 (string-match-p "idle bound" bash-description))
      (push "the description of the bash tool does not name the quiet stretch and the idle bound"
            failures))
    (ignore-errors (delete-directory root t t))
    failures))

(let ((failures (yeah-check--quiet-failures)))
  (dolist (failure failures)
    (message "quiet: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-model-is-told-a-quiet-command-may-be-working.el ends here.
