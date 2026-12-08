;;; check-a-stall-fallback-continues-the-answer.el --- the fallback continues a cut answer -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The budget of the retries of a backend is spent, and the run asks the
;; rest of its question on the model of another backend: the owner
;; decided on 2026-12-05 that a run the provider silenced is a failure
;; of the agent, and the fallback is the road that serves the decision.
;;
;; The live turn of 2026-12-08 12:29 showed the shape the fallback must
;; serve: a provider that delivers the answer and then goes silent.
;; The fallback journals the delivered text the same way the retry
;; journals it, the record of the fallback names the model it left and
;; the model it asked, the record of the retry names the model that
;; stalled, and the rest of the question runs on the model of the other
;; account.
;;
;; Three things are checked here.
;;
;; 1. A stall that delivered text is journaled on the way to the
;;    fallback: the second partial-answer record carries the second
;;    text with its exact byte count.
;; 2. The fallback is journaled from and to, and the re-ask runs on the
;;    model of the other account.
;; 3. The run goes on and ends completed through `finish'.
;;
;; The model here is a FAKE: a provider that stalls twice, an account
;; that stalls and an account that finishes.  No network is touched.
;;
;; Exit codes: 0 — the fallback continues the answer; 1 — it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-model)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defconst yeah-check--stall-reason
  "the provider did not answer within 360 seconds"
  "The reason the silence bound of a request gives.")

(defconst yeah-check--delivered-1
  "The self-portrait is written.  I verified the numbers."
  "The text the first stall delivered.")

(defconst yeah-check--delivered-2
  "The answer continues on the other account.  The map stays unknown."
  "The text the second stall delivered, on the way to the fallback.")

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
provider delivers text and goes silent; the first stall runs on the
account that stalls, the second one on the way to the fallback.  The
action that ends the script is the call of `finish'."
  (let* ((index (aref cell 0))
         (action (if (< index (length script)) (nth index script) 'finish)))
    (aset cell 0 (1+ index))
    (pcase action
      ('stall-text
       (let ((text (if (zerop index)
                       yeah-check--delivered-1
                     yeah-check--delivered-2)))
         (funcall callback
                  (cons 'error yeah-check--stall-reason)
                  (list :error yeah-check--stall-reason
                        :delivered-chars (length text)
                        :delivered-bytes (string-bytes text)
                        :delivered-text text
                        :yeah-model "glm/primary"))))
      (_
       (funcall callback
                (list 'tool-call
                      (list (list :name "finish")
                            (list "the report is complete")
                            (lambda (_answer) nil))))))))

(defun yeah-check--wait (turn)
  "Wait until TURN is done, or ten seconds pass."
  (let ((deadline (+ (float-time) 10)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(defun yeah-check--run (actions)
  "Run the turn with the script ACTIONS and return what happened.
The run sees two accounts: `glm/primary' is the account that stalls,
`zai-fallback' is the model of the backend of the service, and the
fallback of a routed name is a name of the service, as the launch of
two accounts builds it."
  (let* ((root (make-temp-file "yeah-fallback" t))
         (session (yeah-session-open "fallback" root))
         (prompts nil)
         (overrides nil)
         (cell (vector 0))
         (yeah-model-backends
          (list (list :name "glm/primary"
                      :backend 'primary-backend
                      :model 'primary)))
         (yeah-model-catalog (list "zai-fallback"))
         (yeah-turn-retry-delays '(0.2 0.3))
         ;; The delay of a retry and the delay before the fallback ask
         ;; are read when the stall settles, and the timers fire inside
         ;; the wait: the binding holds over the run and the wait.
         (turn (yeah-turn-run
                session "start"
                (lambda (prompt callback)
                  (push prompt prompts)
                  (push (symbol-value 'yeah-model--override) overrides)
                  (yeah-check--play actions cell callback))
                nil 60000 3 nil nil nil nil nil 1)))
    ;; The probe is registered before the timers of the retry fire: the
    ;; first stall is synchronous and calls no tool, and the finish of
    ;; the third ask dispatches against the registry of this check.
    (yeah-check--probe)
    (yeah-check--wait turn)
    (let ((result (list :turn turn
                        :records (yeah-session-records session)
                        :prompts (nreverse prompts)
                        :overrides (nreverse overrides))))
      (ignore-errors (delete-directory root t t))
      result)))

(defun yeah-check--a-fallback-continues-a-cut-answer ()
  "A cut answer is journaled on the way to the fallback, and the rest
of the question runs on the model of the other account."
  (let* ((result (yeah-check--run '(stall-text stall-text)))
         (turn (plist-get result :turn))
         (prompts (plist-get result :prompts))
         (overrides (plist-get result :overrides))
         (records (plist-get result :records))
         (partials (yeah-check--records-of-type records "partial-answer"))
         (second (cadr partials))
         (fallbacks (yeah-check--records-of-type records "model-fallback"))
         (fallback (car fallbacks))
         (retries (yeah-check--records-of-type records "retry"))
         (first-retry (car retries))
         (third-ask (nth 2 prompts)))
    (list
     (yeah-check--fail
      (eq (yeah-turn-state turn) 'completed)
      (format "the run did not go on over the fallback: %S"
              (yeah-turn-state turn)))
     (yeah-check--fail
      (= (length prompts) 3)
      (format "the model was asked %d times, not three" (length prompts)))
     (yeah-check--fail
      (= (length partials) 2)
      (format "the journal holds %d partial answers, not two"
              (length partials)))
     (yeah-check--fail
      (and second
           (= (string-bytes yeah-check--delivered-2)
              (plist-get second :bytes)))
      (format "the fallback does not journal the second delivery: %S"
              (and second (plist-get second :bytes))))
     (yeah-check--fail
      (and second
           (string-match-p "other account"
                           (or (plist-get second :payload) "")))
      "the fallback does not journal the text the second stall delivered")
     (yeah-check--fail
      (and fallback
           (equal "glm/primary" (plist-get fallback :from))
           (equal "zai-fallback" (plist-get fallback :to)))
      (format "the fallback does not name the model it left and asked: %S"
              fallback))
     (yeah-check--fail
      (and first-retry
           (equal "glm/primary" (plist-get first-retry :model)))
      (format "the retry does not name the model that stalled: %S"
              (and first-retry (plist-get first-retry :model))))
     (yeah-check--fail
      (and third-ask
           (equal "zai-fallback" (nth 2 overrides)))
      (format "the re-ask after the fallback did not run on the model of the other account: %S"
              (nth 2 overrides)))
     (yeah-check--fail
      (and third-ask
           (string-match-p "your answer was cut mid-stream" third-ask))
      "the fallback re-ask does not carry the cut answer in front of the model"))))

(let ((failures (delq nil
                     (append
                      (yeah-check--a-fallback-continues-a-cut-answer)))))
  (dolist (failure failures)
    (message "stall-fallback: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-stall-fallback-continues-the-answer.el ends here
