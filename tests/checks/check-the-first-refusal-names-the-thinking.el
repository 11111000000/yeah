;;; check-the-first-refusal-names-the-thinking.el --- the hint rides only a real composition -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The live session of 2026-12-19 (session-2-4c26fe, turn 1) paid
;; three finish attempts, two nudges and 8439 output tokens for one
;; read-only answer: the composition lived in the thinking from the
;; first refusal on, but the first refusal did not say so -- the model
;; had to burn a second round to hear "the composition is already in
;; your last thinking".  Wave i174 moves the hint to the first
;; refusal, and only when the kernel can see the volume
;; (`yeah-turn--answer-in-thinking-p', wave i147): a promise of a
;; composition nobody wrote is the defect the ladder of 2026-12-13
;; paid for (session-2-885f36, 133 planning characters).
;;
;; Checked here end to end, on the fake model:
;;
;; 1. a fat thinking (600 characters) and a finish without words are
;;    refused with the hint -- the nudge names the thinking
;;    composition and still advises only the message text;
;; 2. a thin thinking (60 characters) is refused with the plain first
;;    refusal -- no promise of a composition the kernel cannot see;
;; 3. a model that follows the refusal literally is accepted on the
;;    spot, in one refusal round.
;;
;; Control: the sed that collapses the selection back to the plain
;; refusal
;;   sed -i 's/yeah-turn-delivery-refusal-with-thinking/yeah-turn-delivery-refusal/' lib/yeah-turn.el
;; makes every first refusal carry the hint, the thin case reads a
;; promise the kernel cannot back, and this check turns red.
;;
;; Exit codes: 0 -- the hint rides only a real composition; 1 -- the
;; contract broke.

;;; Code:

(require 'cl-lib)
(require 'yeah-approval)
(require 'yeah-builtins)
(require 'yeah-session)
(require 'yeah-turn)

(defvar yeah-check-hint--asks 0
  "How many times the fake model answered in the current run.")

(defun yeah-check-hint--wait (turn)
  "Wait until TURN is done, or ten seconds pass."
  (let ((deadline (+ (float-time) 10)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(defun yeah-check-hint--nudge-payload (session)
  "Return the payload of the first nudge record of SESSION."
  (let ((nudge (cl-find-if
                (lambda (record)
                  (equal "nudge" (plist-get record :type)))
                (yeah-session-records session))))
    (and nudge (plist-get nudge :payload))))

(defun yeah-check-hint--run (reasoning-chars)
  "Run one turn whose first ask carries REASONING-CHARS of thinking.
The model finishes without words on the first ask and follows the
refusal literally on the second.  Return the finished TURN."
  (let* ((root (make-temp-file "yeah-hint-" t))
         (session (yeah-session-open "refusal-hint" root))
         (asks 0)
         (turn (yeah-turn-run
                session "answer the person"
                (lambda (_prompt callback)
                  (setq asks (1+ asks))
                  (if (= asks 1)
                      (progn
                        (funcall callback
                                 (cons 'reasoning
                                       (make-string reasoning-chars ?a)))
                        (funcall callback
                                 (list 'tool-call
                                       (list (list :name "finish")
                                             (list "the answer was delivered as text")
                                             nil))))
                    (funcall callback
                             (list 'tool-call
                                   (list (list :name "finish")
                                         (list "the answer was delivered as text")
                                         nil))
                             (list :yeah-streamed-text
                                   "Готово: отчёт по числам готов, числа лежат в журнале прогона."))))
                (lambda (request)
                  (or (yeah-approval-no-question-decision request)
                      (yeah-approval-policy-decision request)))
                60000 3)))
    (yeah-check-hint--wait turn)
    turn))

(let ((failures nil))
  ;; The contract of the texts: the hint names the thinking, advises
  ;; only the deliverable road, and never the summary.
  (unless (string-match-p "composition is already written"
                          (yeah-turn-delivery-refusal-with-thinking))
    (push "the hint variant does not name the thinking composition" failures))
  (unless (string-match-p "text of your message"
                          (yeah-turn-delivery-refusal-with-thinking))
    (push "the hint variant does not name the deliverable road" failures))
  (when (string-match-p "into the summary of `finish'"
                        (yeah-turn-delivery-refusal-with-thinking))
    (push "the hint variant advises the summary path the guard does not count"
          failures))
  ;; The fat thinking: the hint rides the first refusal.
  (let ((turn (yeah-check-hint--run 600)))
    (unless (eq (yeah-turn-state turn) 'completed)
      (push (format "the fat run did not complete: %S" (yeah-turn-state turn))
            failures))
    (let ((payload (yeah-check-hint--nudge-payload (yeah-turn-session turn))))
      (unless (and payload (string-match-p "composition is already written" payload))
        (push (format "the fat refusal carries no thinking hint: %S" payload)
              failures))
      (unless (and payload (string-match-p "text of your message" payload))
        (push "the hint refusal stopped advising the message text" failures))))
  ;; The thin thinking: the plain refusal, no promised composition.
  (let ((turn (yeah-check-hint--run 60)))
    (unless (eq (yeah-turn-state turn) 'completed)
      (push (format "the thin run did not complete: %S" (yeah-turn-state turn))
            failures))
    (let ((payload (yeah-check-hint--nudge-payload (yeah-turn-session turn))))
      (unless (and payload (string-match-p "The person has received no answer text" payload))
        (push (format "the thin refusal is not the plain first refusal: %S" payload)
              failures))
      (when (and payload (string-match-p "composition is already written" payload))
        (push "the thin refusal promises a composition the kernel cannot see"
              failures))))
  (dolist (failure failures)
    (message "refusal-hint: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-first-refusal-names-the-thinking.el ends here
