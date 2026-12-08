;;; check-a-stall-that-delivered-text-continues-the-answer.el --- a stall that wrote text continues the answer -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The live turn of 2026-12-08 12:29 (the session-2-8a3604 self-portrait)
;; wrote its whole answer and never settled: the provider went silent
;; after the text, the bound of the request stopped the wait at 360
;; seconds, and the retry asked the same question again as if nothing
;; had been written.  The model started over and the second turn burned
;; 51,871 input and 26,102 output tokens (the usage-summary of turn-2)
;; on work it had already done, and the person watched the preloader
;; spin over an answer that had already arrived.
;;
;; A stall that delivered text is not a drop that delivered nothing.
;; The journal keeps what was written (a `partial-answer' record with the
;; exact byte count), and the transcript of the re-ask carries the text
;; in front of the model, so the retry continues the answer instead of
;; starting it over.
;;
;; Three things are checked here.
;;
;; 1. A stall that delivered text is journaled: the `partial-answer'
;;    record carries the delivered text and its exact byte count.
;; 2. The re-ask tells the model its answer was cut and carries the
;;    delivered text; the run goes on and ends completed.
;; 3. A stall that delivered nothing stays a plain drop: no partial
;;    record, the old behavior.
;;
;; The model here is a FAKE: a provider that stalls after delivering
;; text, and a provider that goes silent before writing a word.  No
;; network is touched.
;;
;; Exit codes: 0 — the cut answer continues and the plain drop does not
;; change; 1 — it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defconst yeah-check--stall-reason
  "the provider did not answer within 360 seconds"
  "The reason the silence bound of a request gives.")

(defconst yeah-check--delivered
  "The self-portrait is written.  I verified the numbers against the journal."
  "The text the provider delivered before it went silent.")

(defun yeah-check--fail (ok message)
  "Return MESSAGE when OK is nil, and nil when OK holds."
  (unless ok
    message))

(defun yeah-check--records-of-type (records type)
  "Return the records of TYPE in RECORDS."
  (cl-remove-if-not (lambda (record)
                      (equal type (plist-get record :type)))
                    records))

(defun yeah-check--probe ()
  "Register the tool the fake model calls, and allow it."
  (yeah-tools-reset-for-test)
  (yeah-perm-rules-reset-for-test)
  (yeah-tools-register
   (list :name "probe" :description "probe" :input nil
         :handler (lambda () "the output of the probe")))
  (yeah-perm-rules-add (yeah-perm-rule-make "probe" "*" 'allow)))

(defun yeah-check--play (script cell callback)
  "Play the next action of SCRIPT into CALLBACK.
CELL holds the place of the script.  `stall-text' is the live shape: the
provider delivered text and went silent.  `stall-plain' is the old shape:
the provider went silent before writing a word.  The action that ends the
script is the call of `finish': a supervised run does not end on words."
  (let* ((index (aref cell 0))
         (action (if (< index (length script)) (nth index script) 'finish)))
    (aset cell 0 (1+ index))
    (pcase action
      ('stall-text
       (funcall callback
                (cons 'error yeah-check--stall-reason)
                (list :error yeah-check--stall-reason
                      :delivered-chars (length yeah-check--delivered)
                      :delivered-bytes (string-bytes yeah-check--delivered)
                      :delivered-text yeah-check--delivered)))
      ('stall-plain
       (funcall callback
                (cons 'error yeah-check--stall-reason)
                (list :error yeah-check--stall-reason)))
      (_
       (funcall callback
                (list 'tool-call
                      (list (list :name "finish")
                            (list "the report is complete")
                            (lambda (_answer) nil))))))))

(defun yeah-check--transport (script record)
  "Return a transport that plays SCRIPT, and that tells RECORD every prompt."
  (let ((cell (vector 0)))
    (lambda (prompt callback)
      (funcall record prompt)
      (yeah-check--play script cell callback))))

(defun yeah-check--wait (turn)
  "Wait until TURN is done, or ten seconds pass."
  (let ((deadline (+ (float-time) 10)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(defun yeah-check--run (actions)
  "Run the turn with the script ACTIONS and return what happened."
  (let* ((root (make-temp-file "yeah-stall" t))
         (session (yeah-session-open "stall" root))
         (prompts nil))
    (yeah-check--probe)
    (let ((turn (yeah-turn-run session "start"
                               (yeah-check--transport
                                actions
                                (lambda (prompt) (push prompt prompts)))
                               nil 60000 3 nil nil nil nil nil)))
      (yeah-check--wait turn)
      (let ((result (list :turn turn
                          :records (yeah-session-records session)
                          :prompts (nreverse prompts))))
        (ignore-errors (delete-directory root t t))
        result))))

(defun yeah-check--a-stall-that-delivered-text-continues ()
  "A cut answer is journaled, and the re-ask continues it."
  (let* ((result (yeah-check--run '(stall-text)))
         (turn (plist-get result :turn))
         (prompts (plist-get result :prompts))
         (records (plist-get result :records))
         (partials (yeah-check--records-of-type records "partial-answer"))
         (partial (car partials))
         (retries (yeah-check--records-of-type records "retry"))
         (again (nth 1 prompts)))
    (list
     (yeah-check--fail
      (eq (yeah-turn-state turn) 'completed)
      (format "the run did not go on after the stall: %S"
              (yeah-turn-state turn)))
     (yeah-check--fail
      (= (length prompts) 2)
      (format "the model was asked %d times, not twice" (length prompts)))
     (yeah-check--fail
      (= (length partials) 1)
      (format "the journal holds %d partial answers, not one"
              (length partials)))
     (yeah-check--fail
      (and partial
           (= (string-bytes yeah-check--delivered)
              (plist-get partial :bytes)))
      (format "the partial answer does not carry its byte count: %S"
              (plist-get partial :bytes)))
     (yeah-check--fail
      (and partial
           (= (length yeah-check--delivered)
              (plist-get partial :chars)))
      (format "the partial answer does not carry its character count: %S"
              (plist-get partial :chars)))
     (yeah-check--fail
      (and partial
           (string-match-p "verified the numbers"
                           (or (plist-get partial :payload) "")))
      "the partial answer does not carry the delivered text")
     (yeah-check--fail
      (= (length retries) 1)
      (format "the journal holds %d retries, not one" (length retries)))
     (yeah-check--fail
      (and again
           (string-match-p "your answer was cut mid-stream" again))
      (format "the re-ask does not tell the model its answer was cut: %S"
              again))
     (yeah-check--fail
      (and again
           (string-match-p "verified the numbers" again))
      "the re-ask does not carry the text that was delivered"))))

(defun yeah-check--a-stall-that-delivered-nothing-stays-a-drop ()
  "A silence that delivered nothing is journaled as a plain drop."
  (let* ((result (yeah-check--run '(stall-plain)))
         (turn (plist-get result :turn))
         (prompts (plist-get result :prompts))
         (records (plist-get result :records))
         (partials (yeah-check--records-of-type records "partial-answer"))
         (retries (yeah-check--records-of-type records "retry")))
    (list
     (yeah-check--fail
      (eq (yeah-turn-state turn) 'completed)
      (format "the run did not go on after the plain stall: %S"
              (yeah-turn-state turn)))
     (yeah-check--fail
      (= (length prompts) 2)
      (format "the model was asked %d times, not twice" (length prompts)))
     (yeah-check--fail
      (null partials)
      (format "the journal holds %d partial answers for a stall that delivered none"
              (length partials)))
     (yeah-check--fail
      (= (length retries) 1)
      (format "the journal holds %d retries, not one" (length retries))))))

(let ((failures (delq nil
                     (append
                      (yeah-check--a-stall-that-delivered-text-continues)
                      (yeah-check--a-stall-that-delivered-nothing-stays-a-drop)))))
  (dolist (failure failures)
    (message "stall-continuation: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-stall-that-delivered-text-continues-the-answer.el ends here
