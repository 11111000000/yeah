;;; check-the-measurement-asks-with-the-prompt-of-the-product.el --- the measurement asks with the prompt of the product -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The measurement of a run asks the model with a prompt.  The instrument of
;; the measurement used to build a prompt of its own -- one line that named
;; the directory of the repository -- and the product asks with the prelude
;; of the harness and, since wave 141, with the tree of the project in it.
;; A measurement that asks with another prompt measures another agent than
;; the one the person talks to.
;;
;; Two things are checked here.
;;
;; 1. The instrument asks with the prompt of the product.
;; 2. The prompt of the product carries the map of the project, so that the
;;    instrument measures the agent that has the map and not the agent that
;;    walks the project by hand.
;;
;; No network is touched and no model is asked.
;;
;; Exit codes: 0 -- the instrument asks with the prompt of the product;
;; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-product)

(defun yeah-check--instrument ()
  "Return the text of the instrument of the measurement."
  (with-temp-buffer
    (insert-file-contents
     (expand-file-name "bench/measure-a-study.el" default-directory))
    (buffer-string)))

(defun yeah-check--failures ()
  "Return the ways in which the instrument does not ask with the prompt of the product."
  (let* ((text (yeah-check--instrument))
         (root (make-temp-file "yeah-instrument" t))
         (prompt nil)
         (failures nil))
    (unless (string-match-p "(yeah-product--system-prompt root)" text)
      (push "the instrument of the measurement does not ask with the prompt of the product"
            failures))
    (with-temp-file (expand-file-name "README.md" root)
      (insert "the readme of the project\n"))
    (setq prompt (yeah-product--system-prompt root))
    (unless (string-match-p "README" prompt)
      (push "the prompt of the product carries no map of the project"
            failures))
    (ignore-errors (delete-directory root t t))
    failures))

(let ((failures (yeah-check--failures)))
  (dolist (failure failures)
    (message "instrument: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-measurement-asks-with-the-prompt-of-the-product.el ends here
