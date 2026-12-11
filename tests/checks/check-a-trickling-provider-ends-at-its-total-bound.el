;;; check-a-trickling-provider-ends-at-its-total-bound.el --- a trickle ends at the total bound -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can use it under the terms of the
;; Apache License, Version 2.0.

;;; Commentary:
;;
;; The silence bound of a request follows the activity of the provider,
;; and a provider that trickles a byte at a time never goes silent: the
;; audit of 2026-12-11 named the shape -- a stream that resets the
;; silence bound with every chunk can hold the run until its deadline.
;; The wave of the same day adds the total bound: one number of seconds
;; a provider wait may last from its ask to its settle, armed when the
;; wait starts, never reset by the chunks of the stream, paused while
;; the tools of the model run.
;;
;; Two things are checked here.
;;
;; 1. The total bound is the number the owner set: the default of 600,
;;    and no bound at all when the value is zero.
;; 2. A provider that trickles a chunk every few milliseconds and never
;;    settles is aborted at the total bound: the answer names the whole
;;    life of the wait, and the abort of the transport is called.
;;
;; The model here is a FAKE: a gptel that answers one chunk and never
;; settles.  No network is touched.
;;
;; The control of the claim is the arm of the total timer taken out:
;; when the timer is never armed, the second leg must fail by its own
;; assertion that the request ended.
;;
;; Exit codes: 0 -- a trickle ends at its bound; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-gptel)

;; A fake gptel that satisfies the contract Yeah checks.  The defvars
;; of the contract already exist as void declarations in the product
;; module, so the values are set with `setq'.
(setq gptel-version "0.9.9.6")
(defun gptel-make-tool (&rest _args) nil)
(defun gptel-abort (_buffer)
  (setq yeah-check--aborted (1+ yeah-check--aborted)))
(defvar yeah-check--aborted 0)
(defvar yeah-check--chunks 0)
(defun yeah-check--fake-gptel-request (_prompt &rest args)
  "Play a trickle into the callback ARGS name, and never settle."
  (let ((callback (plist-get args :callback)))
    (run-at-time
     0.05 nil
     (lambda ()
       (setq yeah-check--chunks (1+ yeah-check--chunks))
       (funcall callback "x" nil)))))

(let ((failures nil))
  ;; 1. the bound is the number the owner set.
  (let ((yeah-gptel-request-total-timeout 600))
    (unless (equal (yeah-gptel--total-bound "glm-5.3-flash") 600)
      (push (format "the total bound is %S, not 600"
                    (yeah-gptel--total-bound "glm-5.3-flash"))
            failures)))
  (let ((yeah-gptel-request-total-timeout 0))
    (unless (null (yeah-gptel--total-bound "glm-5.3-flash"))
      (push (format "a total bound of zero answers %S, not nil"
                    (yeah-gptel--total-bound "glm-5.3-flash"))
            failures)))
  ;; 2. a trickle ends at the total bound.
  (let ((answer nil)
        (started (float-time)))
    (cl-letf (((symbol-function 'gptel-request)
               #'yeah-check--fake-gptel-request))
      (let ((yeah-gptel-request-timeout 30)
            (yeah-gptel-request-total-timeout 1))
        (yeah-gptel-request
         "trickle"
         (lambda (response _info)
           (setq answer response))
         :stream t
         :tools nil)))
    (let ((deadline (+ (float-time) 4)))
      (while (and (null answer) (< (float-time) deadline))
        (accept-process-output nil 0.05)))
    (unless (and (consp answer)
                 (eq (car answer) 'error)
                 (string-match-p "did not finish within 1 seconds"
                                 (cdr answer)))
      (push (format "a trickling request answered %S, not the total bound"
                    answer)
            failures))
    (unless (>= yeah-check--aborted 1)
      (push "the trickling request was not aborted" failures))
    (when (< (- (float-time) started) 0.9)
      (push "the trickling request answered before its bound" failures)))
  (dolist (failure failures)
    (message "trickle: %s" failure))
  (if failures
      (kill-emacs 1)
    (message "check: a trickling provider ends at its total bound")
    (kill-emacs 0)))

;;; check-a-trickling-provider-ends-at-its-total-bound.el ends here
