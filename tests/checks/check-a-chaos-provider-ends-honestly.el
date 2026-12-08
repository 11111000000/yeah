;;; check-a-chaos-provider-ends-honestly.el --- a provider of every failure shape ends a run that says the truth -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The failures of a provider come in shapes, and the run must end
;; honestly in every one of them: a drop is asked again, a busy provider
;; is waited for, a stall that delivered text is continued, a refusal
;; ends the run, and a budget that is spent says why.  The shapes were
;; each checked on their own script; this check throws them at the run
;; in seeded random orders, so a sequence nobody scripted cannot leave
;; the run hanging in `deciding' or end it without a record of why.
;;
;; Three seeded orders are checked here.  Every run of them must reach a
;; terminal state, and a completed run carries a record of `finish'
;; while a failed run carries the record that names its failure.
;;
;; The model here is a FAKE: a provider that plays the shapes from the
;; seed.  The seed is fixed, so the check is deterministic.  No network
;; is touched.
;;
;; Exit codes: 0 -- every seeded chaos ended honestly; 1 -- it did not.

;;; Code:

(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defconst yeah-check--shapes
  '(drop busy stall-text stall-plain refuse tool)
  "The shapes of a provider the chaos plays.")

(defun yeah-check--fail (ok message)
  "Return MESSAGE when OK is nil, and nil when OK holds."
  (unless ok
    message))

(defun yeah-check--records-of-type (records type)
  "Return the records of TYPE in RECORDS."
  (cl-remove-if-not (lambda (record)
                      (equal type (plist-get record :type)))
                    records))

(defun yeah-check--next-seed (cell)
  "Return the next pseudo-random number of the LCG in CELL."
  (aset cell 0 (% (+ (* (aref cell 0) 1103515245) 12345)
                  2147483648)))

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
CELL holds the place of the script.  A stall carries the text of its
stream in the info, the way the bound of gptel names what was
delivered.  The action that ends the script is the call of `finish'."
  (let* ((index (aref cell 0))
         (action (if (< index (length script)) (nth index script) 'finish)))
    (aset cell 0 (1+ index))
    (pcase action
      ('drop
       (funcall callback
                (cons 'error "Curl failed with exit code 28")
                (list :error "Curl failed with exit code 28")))
      ('busy
       (funcall callback
                (cons 'error "the provider is busy")
                (list :error "the provider is busy" :http-status "529")))
      ('stall-text
       (funcall callback
                (cons 'error "the provider did not answer within 240 seconds")
                (list :error "the provider did not answer within 240 seconds"
                      :delivered-chars 12
                      :delivered-bytes 12
                      :delivered-text "partial words"
                      :yeah-model "glm/primary")))
      ('stall-plain
       (funcall callback
                (cons 'error "the provider did not answer within 240 seconds")
                (list :error "the provider did not answer within 240 seconds")))
      ('refuse
       (funcall callback
                (cons 'error "the provider refused the request")
                (list :error "the provider refused the request"
                      :http-status "400")))
      ('tool
       (funcall callback
                (list 'tool-call
                      (list (list :name "probe") (list)
                            (lambda (_value)
                              (yeah-check--play script cell callback))))))
      (_
       (funcall callback
                (list 'tool-call
                      (list (list :name "finish")
                            (list "the work is done")
                            (lambda (_answer) nil))))))))

(defun yeah-check--wait (turn)
  "Wait until TURN is done, or twenty seconds pass."
  (let ((deadline (+ (float-time) 20)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(defun yeah-check--chaos-run (seed)
  "Run one turn of a provider that plays the shapes of SEED."
  (let* ((root (make-temp-file "yeah-chaos" t))
         (session (yeah-session-open "chaos" root))
         (cell (vector seed))
         (script
          (let ((steps nil))
            (dotimes (_ 12)
              (yeah-check--next-seed cell)
              (push (nth (% (aref cell 0) (length yeah-check--shapes))
                         yeah-check--shapes)
                    steps))
            (nreverse steps)))
         (prompts nil))
    (yeah-check--probe)
    (let* ((yeah-turn-retry-delays '(0.05 0.1))
           (turn (yeah-turn-run
                  session "start"
                  (let ((place (vector 0)))
                    (lambda (prompt callback)
                      (push prompt prompts)
                      (yeah-check--play script place callback)))
                  nil 60000 3 nil nil nil nil nil 2)))
      (yeah-check--wait turn)
      (let ((result (list :turn turn
                          :records (yeah-session-records session)
                          :prompts (nreverse prompts))))
        (ignore-errors (delete-directory root t t))
        result))))

(let ((failures nil))
  (dolist (seed '(1 424242 987654321))
    (let* ((result (yeah-check--chaos-run seed))
           (turn (plist-get result :turn))
           (records (plist-get result :records))
           (prompts (plist-get result :prompts))
           (state (yeah-turn-state turn))
           (finishes (yeah-check--records-of-type records "finish"))
           (failed (append (yeah-check--records-of-type records "error")
                           (yeah-check--records-of-type records "unfinished"))))
      (unless (yeah-turn-done turn)
        (push (format "seed %d: the run never ended (state %S, %d asks)"
                      seed state (length prompts))
              failures))
      (unless (memq state '(completed failed))
        (push (format "seed %d: the run ended in a state that is not terminal: %S"
                      seed state)
              failures))
      (unless (<= (length prompts) 60)
        (push (format "seed %d: the model was asked %d times -- the chaos ran unbounded"
                      seed (length prompts))
              failures))
      (when (and (eq state 'completed) (null finishes))
        (push (format "seed %d: a completed run carries no record of finish" seed)
              failures))
      (when (and (eq state 'failed) (null failed))
        (push (format "seed %d: a failed run carries no record that names the failure" seed)
              failures))))
  (dolist (failure failures)
    (message "chaos: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-chaos-provider-ends-honestly.el ends here
