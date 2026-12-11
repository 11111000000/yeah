;;; check-a-run-that-finishes-without-words-delivers-its-thinking.el --- a run does not finish silently -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The live session of 2026-12-11 (session-2-e8ed40) ended three runs
;; as completed with zero assistant-message records: the model
;; composed its answers in thinking, called `finish', and every
;; summary claimed a delivery the journal contradicts.  The kernel
;; counts a finish call as an answer, so nothing in the machine
;; disagreed.
;;
;; Since wave i75 a lone `finish' that carries no words for the person,
;; after a substantial final block of thinking, is refused with the
;; truth once; a second such finish delivers that block as the message,
;; marked as coming from thinking, and the finish record says so.
;;
;; The model here is a FAKE with the live shape: it writes a long
;; answer into reasoning and calls `finish' with a summary that claims
;; delivery.  No network is touched.
;;
;; Exit codes: 0 -- the person receives the words; 1 -- they do not.

;;; Code:

(require 'cl-lib)
(require 'yeah-session)
(require 'yeah-turn)

(defun yeah-check--thinking (ask)
  "Return the long answer the fake model composes in its thinking.
ASK is the number of the request: the second composition is new text,
because the run journals only the reasoning it has not seen."
  (concat (make-string 600 (+ ?a ask -1))
          (if (= ask 2) " THE-FINAL-COMPOSITION " " the first composition ")
          (make-string 600 (+ ?b ask -1))))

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
  (let* ((root (make-temp-file "yeah-finish-delivery" t))
         (session (yeah-session-open "finish-delivery" root))
         (asks 0)
         (turn nil))
    (setq turn
          (yeah-turn-run
           session "answer the person"
           (lambda (_prompt callback)
             (setq asks (1+ asks))
             ;; The live shape: the whole answer is reasoning, and the
             ;; finish summary claims a delivery that never happened.
             ;; The call carries no continuation of its own, so the
             ;; refusal of the run asks the model again itself.
             (funcall callback
                      (cons 'reasoning (yeah-check--thinking asks)))
             (funcall callback
                      (list 'tool-call
                            (list (list :name "finish")
                                  (list "the answer was delivered as text")
                                  nil))))
           nil 60000 3))
    (yeah-check--wait turn)
    (let* ((records (yeah-session-records session))
           (nudges (yeah-check--records-of-type records "nudge"))
           (messages (yeah-check--records-of-type records "assistant-message"))
           (finishes (yeah-check--records-of-type records "finish")))
      (unless (eq (yeah-turn-state turn) 'completed)
        (push (format "the run did not complete: %S" (yeah-turn-state turn))
              failures))
      (unless (and nudges
                   (string-match-p "no answer text"
                                   (plist-get (car nudges) :payload)))
        (push "the first finish without words was not refused with the truth"
              failures))
      (unless (>= asks 2)
        (push (format "the model was asked %d times, not twice" asks)
              failures))
      (unless (and (= 1 (length messages))
                   (plist-get (car messages) :from-thinking)
                   (string-match-p "THE-FINAL-COMPOSITION"
                                   (plist-get (car messages) :payload)))
        (push "the final thinking was not delivered as the message"
              failures))
      (unless (and (= 1 (length finishes))
                   (plist-get (car finishes) :from-thinking))
        (push "the finish record does not name the delivery from thinking"
              failures)))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "finish-delivery: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-run-that-finishes-without-words-delivers-its-thinking.el ends here.
