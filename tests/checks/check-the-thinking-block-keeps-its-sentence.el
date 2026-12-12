;;; check-the-thinking-block-keeps-its-sentence.el --- the road is one sentence -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The live session of 2026-12-11 (session-3-ba4315) carried the
;; provider shape whose reasoning is continuous across the rounds of a
;; turn: every boundary between the requests joined the road mid-word
;; («…где Yeah | пишется…», «…журнал, бу | фер…»).  Two logics of the
;; same family were open in the plan.
;;
;; 1. The block reset landed on the tool-end of a refusal: a refusal
;;    changes no world and no composition, so the road continues
;;    through it -- and a reset here cut the delivered answer into
;;    fragments.  Wave i99: the refusal does not reset the block.
;; 2. A block that opens mid-sentence opened the delivered answer on a
;;    fragment of the road.  Wave i99: the head is dropped at the first
;;    sentence boundary inside the block, and the cut never takes the
;;    answer below the substance threshold.
;;
;; The model here is a FAKE whose road is continuous across the calls.
;; No network is touched.
;;
;; Exit codes: 0 -- the road survives the refusals whole and the splice
;; never opens the answer; 1 -- either logic broke.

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

(defun yeah-check--finish-call (summary)
  "Return a lone call of `finish' whose SUMMARY claims a delivery."
  (list 'tool-call
        (list (list :name "finish")
              (list summary)
              nil)))

(defun yeah-check--probe ()
  "Register the tool the fake model reads through, and allow the tools."
  (yeah-tools-reset-for-test)
  (yeah-perm-rules-reset-for-test)
  (yeah-tools-register
   (list :name "probe" :description "probe"
         :input (list (list :name "step" :type 'string))
         :handler (lambda (step) (format "the output of the probe %s" step))))
  (yeah-perm-rules-add (yeah-perm-rule-make "probe" "*" 'allow))
  (yeah-perm-rules-add (yeah-perm-rule-make "finish" "*" 'allow)))

(let ((failures nil))

  ;; Shape 1 -- the refusals do not reset the road: the composition of
  ;; the second round carries the words of the first.
  (let ((failures-refusal nil))
    (let* ((root (make-temp-file "yeah-road-refusal" t))
           (session (yeah-session-open "road-refusal" root))
           (turn nil))
      (setq turn
            (yeah-turn-run
             session "answer the person"
             (lambda (_prompt callback)
               (setq yeah-check--asks (1+ yeah-check--asks))
               ;; The road is continuous: the composition names the part
               ;; of the road it continues, and the finish claims a
               ;; delivery the journal contradicts, so the ladder walks.
               (funcall callback
                        (cons 'reasoning
                              (format
                               "%d: ЧАСТЬ-ПЕРВАЯ заканчивается словами первой части. %s"
                               yeah-check--asks (make-string 600 ?ж))))
               (funcall callback
                        (list 'tool-call
                              (list (list :name "finish")
                                    (list "the answer was delivered as text")
                                    nil))))
             (lambda (request)
               (or (yeah-approval-no-question-decision request)
                   (yeah-approval-policy-decision request)))
             60000 3))
      (yeah-check--wait turn)
      (let* ((records (yeah-session-records session))
             (messages (yeah-check--records-of-type records "assistant-message"))
             (bottom (cl-find-if
                      (lambda (r) (plist-get r :from-thinking))
                      messages)))
        (unless (eq (yeah-turn-state turn) 'completed)
          (push (format "refusal: the run did not complete: %S"
                        (yeah-turn-state turn))
                failures-refusal))
        (unless (and bottom
                     (string-match-p "ЧАСТЬ-ПЕРВАЯ"
                                     (or (plist-get bottom :payload) "")))
          (push "refusal: the road through the refusals was cut -- the words of the first round left the answer"
                failures-refusal)))
      (ignore-errors (delete-directory root t)))
    (dolist (failure failures-refusal)
      (message "refusal-road: %s" failure))
    (setq failures (append failures failures-refusal)))

  ;; Shape 2 -- the splice: the road continues mid-word across a real
  ;; tool result, and the delivered answer must not open on the
  ;; fragment.
  (let ((failures-splice nil))
    (let* ((root (make-temp-file "yeah-road-splice" t))
           (session (yeah-session-open "road-splice" root))
           (turn nil))
      ;; The ask counter of shape 1 must not answer for shape 2: the
      ;; probe round is the first answer of this scenario.
      (setq yeah-check--asks 0)
      (yeah-check--probe)
      (setq turn
            (yeah-turn-run
             session "answer the person"
             (lambda (_prompt callback)
               (setq yeah-check--asks (1+ yeah-check--asks))
               (if (= yeah-check--asks 1)
                   (progn
                     ;; The road stops mid-word: the reset of the tool
                     ;; result lands inside «процеса».
                     (funcall callback
                              (cons 'reasoning
                                    (concat "Рабочий процес идёт по плану и продолжает дорогу "
                                            (make-string 600 ?ж))))
                     (funcall callback
                              (list 'tool-call
                                    (list (list :name "probe")
                                          (list "step")
                                          (lambda (_value)
                                            ;; The road continues: the
                                            ;; composition follows the
                                            ;; tool result mid-word.
                                            (funcall callback
                                                     (cons 'reasoning
                                                           (concat "с идёт дальше по плану. ОТВЕТ-ЦЕЛИКОМ: рекурсия решает задачу через собственные вызовы, и дорога держится целиком, потому что каждый отказ не меняет мир. "
                                                                   (make-string 600 ?ж))))
                                            (funcall callback
                                                     (yeah-check--finish-call
                                                      "the answer was delivered as text")))))))
                 ;; The road continues: the composition follows, titled.
                 (funcall callback
                          (yeah-check--finish-call
                           "the answer was delivered as text"))))
             (lambda (request)
               (or (yeah-approval-no-question-decision request)
                   (yeah-approval-policy-decision request)))
             60000 3))
      (yeah-check--wait turn)
      (let* ((records (yeah-session-records session))
             (messages (yeah-check--records-of-type records "assistant-message"))
             (bottom (cl-find-if
                      (lambda (r) (plist-get r :from-thinking))
                      messages)))
        (unless (eq (yeah-turn-state turn) 'completed)
          (push (format "splice: the run did not complete: %S"
                        (yeah-turn-state turn))
                failures-splice))
        (unless (and bottom
                     (string-match-p "ОТВЕТ-ЦЕЛИКОМ"
                                     (or (plist-get bottom :payload) "")))
          (push "splice: the answer itself left the delivery" failures-splice))
        (dolist (m messages)
          (message "SPLICE-MSG ft=%S head=%s" (plist-get m :from-thinking)
                   (substring (or (plist-get m :payload) "") 0 (min 90 (length (or (plist-get m :payload) ""))))))
        (unless (and bottom
                     (string-prefix-p
                      "ОТВЕТ-ЦЕЛИКОМ"
                      (or (plist-get bottom :payload) "")))
          (push "splice: the delivered answer opened on the fragment of the road"
                failures-splice)))
      (ignore-errors (delete-directory root t)))
    (dolist (failure failures-splice)
      (message "splice-road: %s" failure))
    (setq failures (append failures failures-splice)))

  (dolist (failure failures)
    (message "thinking-sentence: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-thinking-block-keeps-its-sentence.el ends here.
