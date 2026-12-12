;;; check-the-refusal-advises-only-deliverable-paths.el --- one contract, one predicate -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The live session of 2026-12-12 (session-2-de7533) proved the
;; contradiction at the heart of the first refusal: the text advised
;; "put the answer itself into the summary of `finish' and call it
;; again", while the guard that judges the next finish --
;; `yeah-turn--delivered-text-p' -- counts only the words of an
;; assistant-message and never the summary.  A model that followed the
;; advice literally was refused again: the instruction of the protocol
;; and the predicate of the acceptance disagreed, and every round of
;; that disagreement paid a full provider request.
;;
;; Wave i98 makes the refusal advise only paths the predicate accepts:
;; the message channel is the road, and the summary is named as the
;; road it is not.  The check holds the shape end to end: a model that
;; follows the refusal literally -- writes the answer as the text of
;; its message and calls `finish' again -- is accepted on the spot.
;;
;; Exit codes: 0 -- the refusal advises only deliverable paths and the
;; literal follower is accepted; 1 -- the contract and the predicate
;; disagree again.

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

(let ((failures nil))
  ;; The contract: the refusal advises the message channel and never
  ;; the summary the guard does not count.
  (unless (string-match-p "text of your message"
                          yeah-turn-delivery-refusal)
    (push "the refusal does not name the deliverable road (the message text)" failures))
  (when (string-match-p "into the summary of `finish'"
                        yeah-turn-delivery-refusal)
    (push "the refusal still advises the summary path the predicate does not count"
          failures))
  (unless (string-match-p "The summary is not the road"
                          yeah-turn-delivery-refusal)
    (push "the refusal does not say the summary is not the road" failures))

  ;; The end-to-end shape: a model that follows the refusal literally
  ;; is accepted on the spot.
  (let* ((root (make-temp-file "yeah-contract" t))
         (session (yeah-session-open "refusal-contract" root))
         (turn nil))
    (setq turn
          (yeah-turn-run
           session "answer the person"
           (lambda (_prompt callback)
             (setq yeah-check--asks (1+ yeah-check--asks))
             (if (= yeah-check--asks 1)
                 (progn
                   ;; The finish without words: the refusal fires.
                   (funcall callback
                            (cons 'reasoning
                                  (concat (make-string 600 ?a)
                                          " THE-FINAL-COMPOSITION ")))
                   (funcall callback
                            (list 'tool-call
                                  (list (list :name "finish")
                                        (list "the answer was delivered as text")
                                        nil))))
               ;; The model follows the refusal literally: the answer is
               ;; the text of the message, and the finish rides with it.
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
           60000 3))
    (yeah-check--wait turn)
    (let* ((records (yeah-session-records session))
           (messages (yeah-check--records-of-type records "assistant-message"))
           (substantive (cl-remove-if-not
                         (lambda (r)
                           (and (not (plist-get r :progress))
                                (>= (length (or (plist-get r :payload) ""))
                                    yeah-turn-delivery-min-text-chars)))
                         messages)))
      (unless (eq (yeah-turn-state turn) 'completed)
        (push (format "the literal follower was not accepted: %S" (yeah-turn-state turn))
              failures))
      (unless (= 2 yeah-check--asks)
        (push (format "the refusal cost %d rounds, not one" (1- yeah-check--asks)) failures))
      (unless (= 1 (length substantive))
        (push (format "the delivered answer is missing: %d substantive messages"
                      (length substantive))
              failures)))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "refusal-contract: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-refusal-advises-only-deliverable-paths.el ends here.
