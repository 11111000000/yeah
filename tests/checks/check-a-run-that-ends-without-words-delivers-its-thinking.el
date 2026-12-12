;;; check-a-run-that-ends-without-words-delivers-its-thinking.el --- the bottom of the ladder is not silence -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The live session of 2026-12-12 (session-2-de7533, the run of
;; 06:07 UTC) died exactly at the bottom of the delivery ladder: the
;; model composed its whole answer in thinking, the budget demand had
;; spent the ceiling of the wrap-ups, and the second `finish' the
;; model brought was swallowed by `--end-on-report' -- the run ended
;; unfinished with zero delivered words, and the journal held not even
;; the record of the refused call.  Wave i96 gives the ladder its
;; bottom: a run whose composed answer sits whole in its final
;; thinking delivers it at the last resort -- the message is marked as
;; coming from thinking, the finish record says the call was the
;; harness's, and the run ends completed.  Silence is not a terminal
;; state of a run that holds its words.
;;
;; Two shapes are checked here.
;;
;; 1. The live shape: a finish without words, then a tool call whose
;;    settled output crosses the budget, then a second finish without
;;    words -- the wrap-up ceiling is spent, and the run delivers the
;;    composition instead of dying.
;; 2. The thinking-only shape: the model answers only with reasoning,
;;    the nudges are spent, and the run delivers the composition.
;;
;; The model here is a FAKE with the live shape; no network is touched.
;;
;; Exit codes: 0 -- both runs deliver their words; 1 -- either ends in
;; silence.

;;; Code:

(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defconst yeah-check--bottom-budget 10
  "The budget of the output tokens of the first run of the check.
The budget is small so that the check is fast; the number is a parameter
of the kernel and not a constant of the check.")

(defun yeah-check--composition (ask)
  "Return the long composition the fake model writes in its thinking.
ASK names the request: every composition is new text, because the run
journals only the reasoning it has not seen.  The composition of the
third request carries THE-FINAL-COMPOSITION, the marker the check reads
in the delivered answer."
  (concat (make-string 600 (+ ?a ask -1))
          (if (>= ask 3) " THE-FINAL-COMPOSITION " (format " draft %d " ask))
          (make-string 600 (+ ?b ask -1))))

(defun yeah-check--probe ()
  "Register the tool the fake model calls, and allow the tools of the check."
  (yeah-tools-reset-for-test)
  (yeah-perm-rules-reset-for-test)
  (yeah-tools-register
   (list :name "probe" :description "probe"
         :input (list (list :name "step" :type 'string))
         :handler (lambda (step) (format "the output of the probe %s" step))))
  (yeah-perm-rules-add (yeah-perm-rule-make "probe" "*" 'allow))
  (yeah-perm-rules-add (yeah-perm-rule-make "finish" "*" 'allow)))

(defun yeah-check--wait (turn)
  "Wait until TURN is done, or twenty seconds pass."
  (let ((deadline (+ (float-time) 20)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(defun yeah-check--records-of-type (records type)
  "Return the records of TYPE in RECORDS."
  (cl-remove-if-not
   (lambda (record)
     (equal type (plist-get record :type)))
   records))

(defun yeah-check--finish-call (summary)
  "Return a lone call of `finish' whose SUMMARY claims a delivery."
  (list 'tool-call
        (list (list :name "finish")
              (list summary)
              nil)))

(let ((failures nil))

  ;; Shape 1 -- the live shape: the wrap-up ceiling, spent by the
  ;; budget demand, eats the second finish without words; the bottom
  ;; delivers the composition.
  (let ((failures-budget nil))
    (let* ((root (make-temp-file "yeah-bottom-budget" t))
           (session (yeah-session-open "bottom-budget" root))
           (asks 0)
           (turn nil))
      (yeah-check--probe)
      (setq turn
            (yeah-turn-run
             session "answer the person"
             (lambda (_prompt callback)
               (setq asks (1+ asks))
               (pcase asks
                 (1
                  ;; The first finish without words: the ladder refuses
                  ;; it with the truth, and the run asks again.
                  (funcall callback
                           (cons 'reasoning (yeah-check--composition 1)))
                  (funcall callback
                           (yeah-check--finish-call
                            "the answer was delivered as text")))
                 (2
                  ;; A tool call whose settled output crosses the
                  ;; budget: the call is refused with the demand for
                  ;; the report, and the ceiling of the wrap-ups is
                  ;; spent.
                  (funcall callback
                          (cons 'reasoning (yeah-check--composition 2)))
                 (funcall callback
                          (list 'tool-call
                                (list (list :name "probe")
                                      (list "step")
                                      nil))
                          (list :yeah-usage
                                (list :input 100 :output 12))))
                 (_
                  ;; The second finish without words: the ladder wants
                  ;; to refuse it with the synthesis demand, but the
                  ;; wrap-up ceiling is spent -- the bottom delivers.
                  (funcall callback
                           (cons 'reasoning (yeah-check--composition asks)))
                  (funcall callback
                           (yeah-check--finish-call
                            "the answer was delivered as text")))))
             nil 60000 3 nil nil nil nil nil nil nil nil nil
             yeah-check--bottom-budget))
      (yeah-check--wait turn)
      (let* ((records (yeah-session-records session))
             (nudges (yeah-check--records-of-type records "nudge"))
             (messages (yeah-check--records-of-type records "assistant-message"))
             (finishes (yeah-check--records-of-type records "finish"))
             (unfinished (yeah-check--records-of-type records "unfinished")))
        (unless (eq (yeah-turn-state turn) 'completed)
          (push (format "budget: the run did not complete: %S"
                        (yeah-turn-state turn))
                failures-budget))
        (unless (>= (length nudges) 2)
          (push "budget: the ladder refusal and the budget demand did not both fire"
                failures-budget))
        (unless (cl-some (lambda (record)
                           (string-match-p "no answer text"
                                           (or (plist-get record :payload) "")))
                         nudges)
          (push "budget: the first finish without words was not refused"
                failures-budget))
        (unless (cl-some (lambda (record)
                           (string-match-p "budget of the output tokens"
                                           (or (plist-get record :payload) "")))
                         nudges)
          (push "budget: the run never demanded the report of the spent budget"
                failures-budget))
        (when unfinished
          (push "budget: the bottom delivered the answer, yet the journal still holds an unfinished record"
                failures-budget))
        (unless (= 1 (length messages))
          (push (format "budget: the journal holds %d assistant-messages, not one"
                        (length messages))
                failures-budget))
        (unless (and (= 1 (length messages))
                     (plist-get (car messages) :from-thinking)
                     (string-match-p "THE-FINAL-COMPOSITION"
                                     (or (plist-get (car messages) :payload) "")))
          (push "budget: the composition was not delivered from thinking"
                failures-budget))
        (unless (and (= 1 (length finishes))
                     (plist-get (car finishes) :from-thinking)
                     (plist-get (car finishes) :assisted))
          (push "budget: the finish record does not name the harness's delivery"
                failures-budget)))
      (ignore-errors (delete-directory root t)))
    (dolist (failure failures-budget)
      (message "budget-bottom: %s" failure))
    (setq failures (append failures failures-budget)))

  ;; Shape 2 -- the thinking-only shape: the model answers only with
  ;; reasoning, the nudges are spent, and the bottom delivers.
  (let ((failures-thinking nil))
    (let* ((root (make-temp-file "yeah-bottom-thinking" t))
           (session (yeah-session-open "bottom-thinking" root))
           (asks 0)
           (turn nil))
      (setq turn
            (yeah-turn-run
             session "answer the person"
             (lambda (_prompt callback)
               (setq asks (1+ asks))
               (funcall callback
                       (cons 'reasoning (yeah-check--composition asks)))
               ;; The live shape: the content channel stays silent --
               ;; the whole composition lives in the reasoning.
               (funcall callback ""))
             nil 60000 2))
      (yeah-check--wait turn)
      (let* ((records (yeah-session-records session))
             (messages (yeah-check--records-of-type records "assistant-message"))
             (finishes (yeah-check--records-of-type records "finish"))
             (unfinished (yeah-check--records-of-type records "unfinished")))
        (unless (eq (yeah-turn-state turn) 'completed)
          (push (format "thinking: the run did not complete: %S"
                        (yeah-turn-state turn))
                failures-thinking))
        (unless (>= asks 3)
          (push (format "thinking: the model was asked %d times, not three" asks)
                failures-thinking))
        (when unfinished
          (push "thinking: the bottom delivered the answer, yet the journal still holds an unfinished record"
                failures-thinking))
        ;; The bottom is the one message that holds words: the silent
        ;; shape journals empty answers beside it, and no other message
        ;; may carry substance the person reads as speech.
        (let ((bottom (cl-find-if
                       (lambda (record)
                         (plist-get record :from-thinking))
                       messages)))
          (unless (and bottom
                       (>= (length (or (plist-get bottom :payload) ""))
                           yeah-turn-delivery-min-text-chars)
                       (string-match-p "THE-FINAL-COMPOSITION"
                                       (or (plist-get bottom :payload) "")))
            (push "thinking: the composition was not delivered from thinking"
                  failures-thinking))
          (unless (cl-every
                   (lambda (record)
                     (< (length (or (plist-get record :payload) ""))
                        yeah-turn-delivery-min-text-chars))
                   (remq bottom messages))
            (push "thinking: a stray answer held words on the wire"
                  failures-thinking)))
        (unless (and (= 1 (length finishes))
                     (plist-get (car finishes) :assisted))
          (push "thinking: the finish record does not name the harness's call"
                failures-thinking)))
      (ignore-errors (delete-directory root t)))
    (dolist (failure failures-thinking)
      (message "thinking-bottom: %s" failure))
    (setq failures (append failures failures-thinking)))

  (dolist (failure failures)
    (message "ends-without-words: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-run-that-ends-without-words-delivers-its-thinking.el ends here.
