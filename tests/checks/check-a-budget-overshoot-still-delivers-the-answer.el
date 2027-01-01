;;; check-a-budget-overshoot-still-delivers-the-answer.el --- one round over the budget -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; Wave i301 retargeted the control: the old one nil-ed
;; `yeah-turn--thinking-bottom-p', but the delivery this check
;; exercises rides the in-round `from-thinking' guard (waves i147 and
;; i101), which never consults that predicate -- the control reached
;; the subject yet bit nothing.  The control now nil-es the guard's
;; two disjuncts (delivery-nudged and provider-shape-known), and the
;; check reddens with its own falsifier: the answer did not survive
;; the overshoot.
;;
;; The live session of 2026-12-12 (session-2-de7533) measured the road
;; of a long-thinking run against the budget: one request of the run
;; settled 14,706 output tokens -- the share of the budget that warns
;; (0.8) was crossed inside the round, so the warning arrived on the
;; next settlement at 31,350 of 32,768 tokens (95.7 percent), and the
;; last round overshot the budget to 39,609.  The warning cannot fire
;; inside a round: it rides between the settled requests.
;;
;; The bound the kernel owes a long-thinking run is therefore one
;; round: the budget bites between the rounds, a single round may
;; overshoot it many times over, and the run must still deliver the
;; answer -- the bottom of the delivery ladder (wave i96) carries the
;; composition out of the thinking when the budget demand spent the
;; wrap-up ceiling.  This check holds the shape: one request spends
;; the whole budget four times over, the run walks its ladder, and the
;; person still receives the words.
;;
;; The checkpoints of the output budget are turned off here: since wave
;; i338 the kernel settles the handoff itself at the spent budget, and
;; the ladder this check holds belongs to the demand road that stands
;; when they are off.  The kernel road has its own check
;; (`check-the-kernel-settles-the-handoff-at-the-spent-budget.el').
;;
;; Exit codes: 0 -- the overshoot cost one round and the answer was
;; delivered; 1 -- the overshoot cost the answer.

;;; Code:

(require 'cl-lib)
(require 'yeah-approval)
(require 'yeah-builtins)
(require 'yeah-session)
(require 'yeah-turn)

(defvar yeah-check--asks 0
  "How many times the fake model answered.")

(defun yeah-check--wait (turn)
  "Wait until TURN is done, or ten seconds pass."
  (let ((deadline (+ (float-time) 10)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(defun yeah-check--records-of-type (records type)
  "Return the records of TYPE in RECORDS."
  (cl-remove-if-not
   (lambda (record)
     (equal type (plist-get record :type)))
   records))

(defconst yeah-check--budget 10
  "The budget of the output tokens of the run of the check.")

(defconst yeah-check--overshoot 40
  "The output tokens the single round of the check reports.
Four times the budget: the whole budget spent inside one round of
thinking, the live shape of the long-thinking run.")

(let ((failures nil))
  (let* ((root (make-temp-file "yeah-overshoot" t))
         (session (yeah-session-open "overshoot" root))
         (yeah-turn-output-checkpoint-at 0)
         (turn nil))
    (yeah-tools-reset-for-test)
    (yeah-perm-rules-reset-for-test)
    (yeah-tools-register
     (list :name "probe" :description "probe"
           :input (list (list :name "step" :type 'string))
           :handler (lambda (step) "ok")))
    (yeah-perm-rules-add (yeah-perm-rule-make "probe" "*" 'allow))
    (yeah-perm-rules-add (yeah-perm-rule-make "finish" "*" 'allow))
    (setq turn
          (yeah-turn-run
           session "answer the person"
           (lambda (_prompt callback)
             (setq yeah-check--asks (1+ yeah-check--asks))
             (pcase yeah-check--asks
               (1
                 ;; The single round: the whole budget spent on the
                 ;; thinking of one request, and the finish claims a
                 ;; delivery the journal contradicts.
                 (progn
                   (funcall callback
                            (cons 'reasoning
                                  (concat (make-string 600 ?а)
                                          " ОТВЕТ-ЦЕЛИКОМ: длинное рассуждение завершилось композицией. "
                                          (make-string 600 ?б))))
                   (funcall callback
                            (list 'tool-call
                                  (list (list :name "finish")
                                        (list "the answer was delivered as text")
                                        nil))
                            (list :yeah-usage
                                  (list :input 100 :output yeah-check--overshoot)))))
               (2
                ;; The model reaches for a tool instead of finishing:
                ;; the spent budget refuses the call, and the wrap-up
                ;; ceiling is spent -- the live shape of
                ;; session-2-de7533.
                (funcall callback
                         (list 'tool-call
                               (list (list :name "probe")
                                     (list "step")
                                     nil))))
               (_
                ;; The third answer: the finish without words meets the
                ;; spent wrap-up ceiling, and the bottom delivers.
                (funcall callback
                         (list 'tool-call
                               (list (list :name "finish")
                                     (list "the answer was delivered as text")
                                     nil))))))
           (lambda (request)
             (or (yeah-approval-no-question-decision request)
                 (yeah-approval-policy-decision request)))
           60000 3 nil nil nil nil nil nil nil nil nil
           yeah-check--budget))
    (yeah-check--wait turn)
    (let* ((records (yeah-session-records session))
           (usage (yeah-check--records-of-type records "usage"))
           (messages (yeah-check--records-of-type records "assistant-message"))
           (bottom (cl-find-if
                    (lambda (r) (plist-get r :from-thinking))
                    messages))
           (overshot (cl-remove-if-not
                      (lambda (r) (>= (or (plist-get r :output) 0)
                                      yeah-check--budget))
                      usage)))
      (unless (eq (yeah-turn-state turn) 'completed)
        (push (format "overshoot: the run did not complete: %S" (yeah-turn-state turn))
              failures))
      ;; The bound: one round over the budget, and the run never paid a
      ;; second request that carried tokens over it.
      (unless (= 1 (length overshot))
        (push (format "overshoot: %d requests settled over the budget, not one"
                      (length overshot))
              failures))
      ;; The ladder of the fresh session walks its two steps after the
      ;; overshoot round: the truth, the synthesis demand, the delivery.
      (unless (= 3 yeah-check--asks)
        (push (format "overshoot: the run paid %d asks, not the overshoot round and the two ladder steps"
                      yeah-check--asks)
              failures))
      (unless (and bottom
                   (plist-get bottom :from-thinking)
                   (string-match-p "ОТВЕТ-ЦЕЛИКОМ"
                                   (or (plist-get bottom :payload) "")))
        (push "overshoot: the answer did not survive the overshoot" failures)))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "budget-overshoot: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-budget-overshoot-still-delivers-the-answer.el ends here.
