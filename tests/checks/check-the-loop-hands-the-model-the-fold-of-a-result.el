;;; check-the-loop-hands-the-model-the-fold-of-a-result.el --- canary for the loop -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The report on the window of the context (docs/CONTEXT-WINDOW-REPORT.ru.md,
;; section 6) found the loop of the tools spending the window on what the
;; model never reads: the result of a call arrives bounded by the limit of
;; its execution -- thirty-two thousand characters and more -- and the
;; callback that continues the conversation of the provider puts the whole
;; of it there, although the transcript of the same run folds the same
;; result into the limit of the kind of its call before the model reads
;; it.  The wave 156 closed the gap; this check holds it closed.
;;
;; The check drives `yeah-turn--deliver-results' -- the one place the
;; results of a batch reach the conversation of the provider -- with
;; batches of one call each, and asserts:
;;
;; 1. the string handed to the callback of a call of the reading kind is
;;    the fold of its result: at most the read limit of four thousand
;;    characters and the marker of the fold, and the marker names the true
;;    size of what was not shown;
;; 2. the string handed to the callback of a call of the executing kind is
;;    folded with the limit of a command, six hundred characters;
;; 3. a result that fits the limit of its kind travels whole, with no
;;    marker in it.
;; 4. a result that its execution already bounded -- the registry cut it
;;    to the smaller of the declared limit and the global one, and the
;;    notice of the private artifact rides on the model text -- travels
;;    whole: the claim `a-tool-declares-its-own-limits' promises the
;;    model the tail of its output, and a second fold would cut the
;;    notice and that tail away.
;;
;; The verdict is decided by construction: the control of the claim takes
;; the fold out of the delivery, and the check then fails by its own
;; assertions -- the reading arrives with its forty thousand characters
;; and no marker at all.
;;
;; Exit codes: 0 -- the loop hands the model the fold of a result; 1 -- it
;; does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-context)
(require 'yeah-tools)
(require 'yeah-turn)

(defconst yeah-check--big 40000
  "How many characters the result of the check holds.")

(defconst yeah-check--small 100
  "How many characters a result that fits its limit holds.")

(defun yeah-check--deliver (name length)
  "Deliver one batch of one call of the tool NAME with a result of LENGTH.
Return the string the callback of the call received."
  (let ((delivered nil))
    (yeah-turn--deliver-results
     (list (cons (list (list (list :name name) nil
                             (lambda (value) (push value delivered))))
                 (vector (make-string length ?x))))
     nil)
    (car delivered)))

(let ((failures nil)
      (reading (yeah-check--deliver "read" yeah-check--big))
      (command (yeah-check--deliver "bash" yeah-check--big))
      (passing (yeah-check--deliver "read" yeah-check--small)))
  ;; 1. The reading kind is folded with the limit of a reading.
  (unless (and (< (length reading) (+ yeah-context-read-result-limit 200))
               (> (length reading) 0))
    (push (format "the reading of %d characters arrived as %d: the loop handed the model a string the transcript would have folded into %d"
                  yeah-check--big (length reading)
                  yeah-context-read-result-limit)
          failures))
  (unless (string-match-p "are not shown here" reading)
    (push "the reading arrived without the marker of the fold: the model cannot know what it does not see"
          failures))
  (unless (string-match-p (format "characters of %d" yeah-check--big) reading)
    (push (format "the marker of the fold does not name the true size of the result (%d): the fold lied about what was left out"
                  yeah-check--big)
          failures))
  ;; 2. The executing kind is folded with the limit of a command.
  (unless (< (length command) (+ yeah-context-result-limit 200))
    (push (format "the command of %d characters arrived as %d: the loop handed the model a string the transcript would have folded into %d"
                  yeah-check--big (length command)
                  yeah-context-result-limit)
          failures))
  (unless (string-match-p "are not shown here" command)
    (push "the command arrived without the marker of the fold: the model cannot know what it does not see"
          failures))
  ;; 3. A result that fits its limit travels whole.
  (unless (and (= (length passing) yeah-check--small)
               (not (string-match-p "are not shown here" passing)))
    (push (format "the reading of %d characters arrived as %d and the fold touched it: a result that fits the limit of its kind must travel whole"
                  yeah-check--small (length passing))
          failures))
  ;; 4. A result its execution already bounded travels whole.
  (let* ((result (yeah-result-ok (make-string 30000 ?x) nil t))
         (expected (yeah-result-model-text result))
         (delivered nil))
    (yeah-turn--deliver-results
     (list (cons (list (list (list :name "read") nil
                             (lambda (value) (push value delivered))))
                 (vector result)))
     nil)
    (setq delivered (car delivered))
    (unless (and delivered
                 (= (length delivered) (length expected))
                 (not (string-match-p "are not shown here" delivered)))
      (push (format "the bounded result arrived as %d characters, its model text is %d: a result the execution already bounded must travel whole"
                    (length delivered) (length expected))
            failures)))
  (dolist (failure failures)
    (message "check-the-loop-hands-the-model-the-fold-of-a-result: %s" failure))
  (when failures
    (message "check-the-loop-hands-the-model-the-fold-of-a-result: FAILED")
    (kill-emacs 1))
  (message "check-the-loop-hands-the-model-the-fold-of-a-result: a reading of %d characters arrived as %d, a command of %d as %d, a reading of %d as %d"
           yeah-check--big (length reading)
           yeah-check--big (length command)
           yeah-check--small (length passing))
  (message "check-the-loop-hands-the-model-the-fold-of-a-result: passed")
  (kill-emacs 0))

;;; check-the-loop-hands-the-model-the-fold-of-a-result.el ends here
