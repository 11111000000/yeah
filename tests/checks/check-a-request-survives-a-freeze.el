;;; check-a-request-survives-a-freeze.el --- a frozen request resumes -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The bounds of a request followed the calendar: a timer armed for six
;; seconds fired six seconds later, whatever the main thread did in
;; between.  On the phone the OS suspends the process while the person
;; is away -- the self-study of 2026-12-27 holds a silence of 1 060 000
;; ms that ended the moment the person returned -- and the timer fired
;; on the thaw: the request died as «the provider did not answer within
;; 6 seconds» while its answer may already have sat in the pipe.
;;
;; Three legs, on a FAKE provider and a clock the check holds in its
;; hand.  The clock of the request is handed a time that stands still
;; while the check holds it and jumps by 1 060 seconds when it lets go:
;; the timers of the request run on the real clock, and the bounds count
;; the time the clock of the check says the thread ran.  No network, no
;; provider, no installed gptel.
;;
;; 1. A request two seconds into a six-second bound is held for three
;;    seconds; the clock jumps over the calendar deadline, the provider
;;    answers after that deadline, and the answer reaches the callback.
;; 2. The same freeze beyond a small allowance: the request ends by its
;;    bound, and the stall carries the seconds it was frozen.
;; 3. A thread that never freezes: a provider that never answers ends
;;    the request at its bound, with the info it always answered.
;;
;; The control of the claim is the threshold set to zero: the clock
;; turns off, and the first and the second leg must fail by their own
;; assertions.
;;
;; Exit codes: 0 -- a frozen request resumes and a spent one ends; 1 --
;; it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-gptel)

(setq gptel-version "0.9.9.6")
(defun gptel-make-tool (&rest _args) nil)
(defun gptel-abort (_buffer) nil)

(defvar yeah-check--hold-start 0.0
  "The real second the check starts holding the clock of the request.")
(defvar yeah-check--hold-end 0.0
  "The real second the check lets the clock of the request go.")
(defvar yeah-check--jump 0.0
  "The seconds the clock jumps at the end of the hold.")
(defvar yeah-check--answer-after nil
  "The real seconds till the fake provider answers, or nil for never.")
(defvar yeah-check--answer-text "answer"
  "The text the fake provider answers with.")

(defun yeah-check--now ()
  "Answer a time that stands still inside the hold, then jumps."
  (let ((now (float-time)))
    (+ now
       (- (min (max (- now yeah-check--hold-start) 0.0)
               (max (- yeah-check--hold-end yeah-check--hold-start) 0.0)))
       (if (> now yeah-check--hold-end) yeah-check--jump 0.0))))

(defun yeah-check--fake-gptel-request (_prompt &rest args)
  "Answer the callback ARGS names after `yeah-check--answer-after'."
  (let ((callback (plist-get args :callback)))
    (when yeah-check--answer-after
      (run-at-time yeah-check--answer-after nil
                   (lambda ()
                     (funcall callback yeah-check--answer-text nil)))))
  'yeah-check-fsm)

(defun yeah-check--run (hold-from hold-for jump answer-after allowance)
  "Run one request under a freeze of the clock and return the answer.
The request is bound to six seconds; the clock is held from HOLD-FROM
seconds after the start for HOLD-FOR seconds and jumps by JUMP; the
provider answers after ANSWER-AFTER seconds, or never when that is
nil; ALLOWANCE bounds the freeze the request may be given back.
The answer is what the callback heard, the info is the request info,
and the third value is the real seconds the request waited."
  (let ((answer nil)
        (info nil)
        (started (float-time)))
    (setq yeah-check--hold-start (+ started hold-from)
          yeah-check--hold-end (+ started hold-from hold-for)
          yeah-check--jump jump
          yeah-check--answer-after answer-after)
    (cl-letf (((symbol-function 'yeah-gptel--now) #'yeah-check--now)
              ((symbol-function 'gptel-request)
               #'yeah-check--fake-gptel-request))
      (let ((yeah-gptel-request-timeout 6)
            (yeah-gptel-request-timeout-alist nil)
            (yeah-gptel-request-total-timeout 0)
            (yeah-gptel-freeze-allowance allowance))
        (yeah-gptel-request
         "freeze"
         (lambda (response request-info)
           (setq answer response
                 info request-info))
         :tools nil))
    (let ((deadline (+ started 13)))
      (while (and (null answer) (< (float-time) deadline))
        (accept-process-output nil 0.05)))
    (list answer info (- (float-time) started)))))

(defun yeah-check--frozen-seconds (info)
  "Return the frozen seconds the stall INFO carries, or nil."
  (and (listp info) (plist-get info :yeah-frozen-seconds)))

(let ((failures nil))
  ;; 1. A frozen request resumes: the answer arrives after the
  ;;    calendar deadline, because the freeze was not spent.
  (let* ((result (yeah-check--run 2.0 3.0 1060.0 7.0 3600))
         (answer (nth 0 result))
         (info (nth 1 result))
         (elapsed (nth 2 result)))
    (unless (and (stringp answer) (string= answer "answer"))
      (push (format "leg 1: a frozen request answered %S, not the answer" answer)
            failures))
    (when (and (listp info) (plist-get info :yeah-frozen-seconds))
      (push "leg 1: a resumed request carries a stall record" failures))
    (when (or (< elapsed 6.4) (> elapsed 9.5))
      (push (format "leg 1: the resumed answer arrived after %.1f s" elapsed)
            failures)))
  ;; 2. The same freeze beyond a small allowance ends the request, and
  ;;    the stall names the seconds it was frozen.
  (let* ((result (yeah-check--run 2.0 3.0 1060.0 nil 100))
         (answer (nth 0 result))
         (info (nth 1 result))
         (elapsed (nth 2 result))
         (frozen (yeah-check--frozen-seconds info)))
    (unless (and (consp answer) (eq (car answer) 'error)
                 (string-match-p "did not answer within 6 seconds" (cdr answer)))
      (push (format "leg 2: a spent request answered %S, not its bound" answer)
            failures))
    (unless (and (numberp frozen) (>= frozen 1000))
      (push (format "leg 2: the stall names %S frozen seconds, not 1060" frozen)
            failures))
    (when (> elapsed 11.5)
      (push (format "leg 2: the spent request waited %.1f s" elapsed)
            failures)))
  ;; 3. On a thread that never freezes the bound ends the request as it
  ;;    always did, and the stall carries no frozen seconds.
  (let* ((result (yeah-check--run 0.0 0.0 0.0 nil 3600))
         (answer (nth 0 result))
         (info (nth 1 result))
         (elapsed (nth 2 result)))
    (unless (and (consp answer) (eq (car answer) 'error)
                 (string-match-p "did not answer within 6 seconds" (cdr answer)))
      (push (format "leg 3: a quiet provider answered %S, not its bound" answer)
            failures))
    (when (yeah-check--frozen-seconds info)
      (push "leg 3: an unfrozen request names frozen seconds" failures))
    (when (or (< elapsed 5.4) (> elapsed 8.0))
      (push (format "leg 3: the bound ended the request after %.1f s" elapsed)
            failures)))
  (dolist (failure failures)
    (message "freeze: %s" failure))
  (if failures
      (kill-emacs 1)
    (message "check: a frozen request resumes, a spent one ends")
    (kill-emacs 0)))

;;; check-a-request-survives-a-freeze.el ends here
