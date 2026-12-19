;;; check-a-hung-request-cannot-hang-the-run.el --- a hung provider request cannot hang the run -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The live session of 2026-12-19 (session-4-322527) holds the proof the
;; wave is named for: 69 requests, the last request of the model started
;; at 05:14:38 UTC, and the run answered nothing after it -- no turn-end,
;; no service-exit, no turn-orphaned (the exits of the journal are empty).
;; The 69th request never returned.  The deadline of the run (1800
;; seconds) could not fire: its demand is checked between the requests
;; of the model, and a request that never returns hands the kernel no
;; tick to check it in.
;;
;; The kernel owns the road around every transport call, transport
;; agnostic: the fakes of the tests obey it like gptel does.  A watchdog
;; of `yeah-turn-request-timeout-seconds' seconds (default 900, zero
;; disables) is armed around EVERY transport call -- the first ask and
;; every continuation alike -- and an answer of the transport, any
;; answer, cancels it.  When it fires, the run dies the death a provider
;; error gives it: a structured `error' record that names the timeout
;; with its number, and a run whose state is `failed' -- the road of the
;; spent quota (test-yeah-turn-quota-exhausted.el), which does not
;; retry.
;;
;; Three things are checked here.
;;
;; 1. A transport whose callback is NEVER called cannot hold the run:
;;    the watchdog fires after the bound, the run reaches `failed', and
;;    the journal holds the error record with the number of the bound.
;; 2. An answer of the transport -- any answer, including an error the
;;    provider did give -- cancels the watchdog: an honest slow provider
;;    is not aborted.
;; 3. A bound of zero arms nothing: the run keeps waiting, and the check
;;    itself ends by its own bounded wait.
;;
;; The control of the claim is the arming of the watchdog taken out:
;; with the timer never armed, the run does not finish inside the
;; bounded wait of the check, and the check must fail on that bounded
;; wait -- not hang.
;;
;; The model here is a FAKE: a transport that answers nothing.  No
;; network is touched.  The bound of the watchdog is bound to 2 seconds
;; with `let'; the wait of the check is bounded at 15 seconds.
;;
;; Exit codes: 0 -- the hung request cannot hang the run; 1 -- it can.

;;; Code:

(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defconst yeah-check--wait-limit 15
  "Seconds the check waits for a run to end.  The check must end by its
own bound even when the kernel never ends the run.")

(defconst yeah-check--bound 2
  "Seconds the watchdog is bound to in this check.")

(defun yeah-check--fail (ok message)
  "Return MESSAGE when OK is nil, and nil when OK holds."
  (unless ok
    message))

(defun yeah-check--probe ()
  "Register the tool the fake model calls, and allow it."
  (yeah-tools-reset-for-test)
  (yeah-perm-rules-reset-for-test)
  (yeah-tools-register
   (list :name "probe" :description "probe" :input nil
         :handler (lambda () "the output of the probe")))
  (yeah-perm-rules-add (yeah-perm-rule-make "probe" "*" 'allow)))

(defvar yeah-check--asks nil
  "The prompts the fake transports of this check were asked.
A defvar, not a closed-over parameter: a transport that pushes onto its
own argument pushes onto a binding the leg never reads, and the legs
counted zero asks while the model was asked (the red of the first run
of this check).  Every leg resets it before it runs.")

(defun yeah-check--hung-transport ()
  "Return a transport that records its prompt and never answers.
The callback is kept and never called: the provider the live run met
gave the wire no answer at all."
  (lambda (prompt _callback)
    (push prompt yeah-check--asks)))

(defun yeah-check--honest-slow-transport (delay)
  "Return a transport that records its prompt and answers once.
DELAY is the seconds of the wait before the error answer: the
transport answered, slowly, the way a provider under load answers."
  (lambda (prompt callback)
    (push prompt yeah-check--asks)
    (run-at-time delay nil
                 (lambda ()
                   (funcall callback
                            (cons 'error "the provider answered, slowly")
                            (list :yeah-model "fake"))))))

(defun yeah-check--wait (turn)
  "Wait until TURN is done, or `yeah-check--wait-limit' seconds pass.
The return says whether the run ended inside the bound of the check."
  (let ((deadline (+ (float-time) yeah-check--wait-limit)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))
    (yeah-turn-done turn)))

(defun yeah-check--records-of-type (records type)
  "Return the records of TYPE in RECORDS."
  (cl-remove-if-not (lambda (record)
                      (equal type (plist-get record :type)))
                    records))

(defun yeah-check--timeout-errors (records)
  "Return the error records of RECORDS that name a request timeout."
  (cl-remove-if-not
   (lambda (record)
     (and (equal "error" (plist-get record :type))
          (string-match-p "timed out after"
                          (or (plist-get record :payload) ""))))
   records))

;;; 1. a transport that never answers cannot hold the run

(defun yeah-check--sample-records (session)
  "Return the records of SESSION once the timeout record has landed.
The state flips before the error record lands in the journal: a
single read one tick early failed a green run on a loaded machine
\(the gate of 2026-12-19 read exactly that tick\).  Poll within a
short bound instead of one read."
  (let ((deadline (+ (float-time) 3.0))
        (needle "timed out after")
        (records nil))
    (while (and (< (float-time) deadline)
                (not (string-match-p
                      needle
                      (or (and records
                               (plist-get (car (last records)) :payload))
                          ""))))
      (setq records (yeah-session-records session))
      (sit-for 0.1 t))
    records))


(defun yeah-check--a-hung-request-fails-the-run ()
  "A transport whose callback is never called ends the run failed."
  (let* ((root (make-temp-file "yeah-hung" t))
         (session (yeah-session-open "hung" root)))
    (yeah-check--probe)
    (setq yeah-check--asks nil)
    (let* ((turn (let ((yeah-turn-request-timeout-seconds yeah-check--bound))
                   (yeah-turn-run session "start"
                                  (yeah-check--hung-transport))))
           (started (float-time)))
      (let ((ended (yeah-check--wait turn)))
        (let* ((records (yeah-check--sample-records session))
               (errors (yeah-check--records-of-type records "error"))
               (late-starts
                (cl-remove-if-not
                 (lambda (record)
                   (and (equal "request-started" (plist-get record :type))
                        (> (float-time
                            (date-to-time
                             (plist-get record :timestamp)))
                           (+ started yeah-check--bound 1.0))))
                 records))
               (failures
                (list
                 (yeah-check--fail
                  ended
                  (format "the run did not end inside %s seconds: the watchdog did not fire"
                          yeah-check--wait-limit))
                 (yeah-check--fail
                  (eq (yeah-turn-state turn) 'failed)
                  (format "the run ended in %S, not failed"
                          (yeah-turn-state turn)))
                 (yeah-check--fail
                  (= (length errors) 1)
                  (format "the journal holds %d error records, not one"
                          (length errors)))
                 (yeah-check--fail
                  (and errors
                       (string-match-p
                        (format "timed out after %s seconds" yeah-check--bound)
                        (or (plist-get (car errors) :payload) "")))
                  (format "the error record does not name the timeout of %s seconds: %S"
                          yeah-check--bound
                          (and errors (plist-get (car errors) :payload))))
                 (yeah-check--fail
                  (= (length yeah-check--asks) 1)
                  (format "the model was asked %d times, not once"
                          (length yeah-check--asks)))
                 (yeah-check--fail
                  (null late-starts)
                  "a new request was started after the timeout fired"))))
          (ignore-errors (delete-directory root t t))
          failures)))))

;;; 2. an answer of the transport cancels the watchdog

(defun yeah-check--an-answer-cancels-the-watchdog ()
  "A transport that answers after a wait is not aborted by the watchdog.
The answer here is an error the provider did give: any answer counts."
  (let* ((root (make-temp-file "yeah-slow" t))
         (session (yeah-session-open "slow" root)))
    (yeah-check--probe)
    (setq yeah-check--asks nil)
    (let* ((turn (let ((yeah-turn-request-timeout-seconds yeah-check--bound)
                       ;; The answer here is an error, and the kernel's
                       ;; retry road would schedule asks the leg does not
                       ;; mean to count: the bound of the check is the
                       ;; watchdog, not the retries.  No delays, no
                       ;; retries: the run ends failed after one ask,
                       ;; which is exactly the road the leg watches.
                       (yeah-turn-retry-delays nil))
                   (yeah-turn-run session "start"
                                  (yeah-check--honest-slow-transport
                                   0.5)))))
      (let ((ended (yeah-check--wait turn)))
        (let* ((records (yeah-session-records session))
               (timeouts (yeah-check--timeout-errors records))
               (failures
                (list
                 (yeah-check--fail
                  ended
                  "the run did not end inside the bound of the check")
                 (yeah-check--fail
                  (= (length yeah-check--asks) 1)
                  (format "the model was asked %d times, not once"
                          (length yeah-check--asks)))
                 (yeah-check--fail
                  (null timeouts)
                  "the watchdog fired on a transport that answered"))))
          (ignore-errors (delete-directory root t t))
          failures)))))

;;; 3. a watchdog of zero is no watchdog

(defun yeah-check--a-zero-watchdog-is-no-watchdog ()
  "A bound of zero arms nothing: the run keeps waiting, and the check
itself ends by its own bounded wait."
  (let* ((root (make-temp-file "yeah-zero" t))
         (session (yeah-session-open "zero" root)))
    (yeah-check--probe)
    (setq yeah-check--asks nil)
    (let* ((turn (let ((yeah-turn-request-timeout-seconds 0))
                   (yeah-turn-run session "start"
                                  (yeah-check--hung-transport)))))
      (let ((ended (yeah-check--wait turn)))
        (let* ((records (yeah-session-records session))
               (timeouts (yeah-check--timeout-errors records))
               (failures
                (list
                 (yeah-check--fail
                  (null ended)
                  "the run ended under a watchdog of zero: zero armed a timer")
                 (yeah-check--fail
                  (null timeouts)
                  "the journal holds a timeout under a watchdog of zero")
                 (yeah-check--fail
                  (= (length yeah-check--asks) 1)
                  (format "the model was asked %d times, not once"
                          (length yeah-check--asks))))))
          ;; The run still holds the wait: cancel it, so no timer of a
          ;; later leg of the check answers a run nobody watches.
          (yeah-turn-cancel turn "the check ended")
          (ignore-errors (delete-directory root t t))
          failures)))))

(let ((failures (delq nil
                     (append
                      (yeah-check--a-hung-request-fails-the-run)
                      (yeah-check--an-answer-cancels-the-watchdog)
                      (yeah-check--a-zero-watchdog-is-no-watchdog)))))
  (dolist (failure failures)
    (message "hung: %s" failure))
  (if failures
      (kill-emacs 1)
    (message "check: a hung request cannot hang the run")
    (kill-emacs 0)))

;;; check-a-hung-request-cannot-hang-the-run.el ends here
