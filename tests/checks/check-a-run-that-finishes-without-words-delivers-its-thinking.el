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
          (if (>= ask 2) " THE-FINAL-COMPOSITION " " the first composition ")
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
      ;; Wave i84: the second finish without words is refused with the
      ;; synthesis demand -- the words of the protocol that ask for the
      ;; composed answer on the message channel; the third finish is
      ;; accepted and the kernel delivers the composition.
      (unless (>= asks 3)
        (push (format "the model was asked %d times, not three" asks)
              failures))
      (unless (and (>= (length nudges) 2)
                   (string-match-p "plain text of"
                                   (plist-get (car (last nudges))
                                              :payload)))
        (push "the second finish was not refused with the synthesis demand"
              failures))
      (message "DEBUG s1: count=%S ft=%S marker=%S payload-head=%S"
               (= 1 (length messages))
               (and messages (plist-get (car messages) :from-thinking))
               (and messages (string-match-p "THE-FINAL-COMPOSITION"
                                (plist-get (car messages) :payload)))
               (and messages (substring (plist-get (car messages) :payload)
                                        0 (min 80 (length (plist-get (car messages) :payload))))))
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
  ;; The degenerate delivery of the live session of 2026-12-11
  ;; (session-2-b6f2e4): the content channel handed back one stray
  ;; character -- `T' -- beside the finish, over a full answer
  ;; composed in thinking.  A message below
  ;; `yeah-turn-delivery-min-text-chars' is not words: the finish is
  ;; refused with the truth, and the second finish delivers the final
  ;; composition of the thinking as the message, marked as coming from
  ;; thinking.
  (let ((failures-degenerate nil))
    (let* ((root (make-temp-file "yeah-degenerate" t))
           (session (yeah-session-open "degenerate" root))
           (asks 0)
           (turn nil))
      (setq turn
            (yeah-turn-run
             session "answer the person"
             (lambda (_prompt callback)
               (setq asks (1+ asks))
               (funcall callback
                        (cons 'reasoning
                              (format "Composition %d: %s" asks
                                      (yeah-check--thinking asks))))
               (funcall callback
                        (list 'tool-call
                              (list (list :name "finish")
                                    (list "the answer was delivered as text")
                                    nil))
                        (list :yeah-streamed-text "T")))
             nil 60000 3))
      (yeah-check--wait turn)
      (let* ((records (yeah-session-records session))
             (nudges (yeah-check--records-of-type records "nudge"))
             (messages (yeah-check--records-of-type records "assistant-message"))
             (finishes (yeah-check--records-of-type records "finish")))
        (unless (eq (yeah-turn-state turn) 'completed)
          (push (format "the run did not complete: %S"
                        (yeah-turn-state turn))
                failures-degenerate))
        (unless (and nudges
                     (string-match-p "no answer text"
                                     (plist-get (car nudges)
                                                :payload)))
          (push "the degenerate delivery was not refused with the truth"
                failures-degenerate))
        (unless (and (>= (length nudges) 2)
                     (string-match-p "plain text of"
                                     (plist-get (car (last nudges))
                                                :payload)))
          (push "the degenerate finish was not refused with the synthesis demand"
                failures-degenerate))
        ;; One assistant-message -- the final composition the kernel
        ;; delivered from thinking.  The stray `T' tokens the model
        ;; streamed beside each finish are `stray-text' records since
        ;; wave i83: the journal keeps the fact of them, and no wire
        ;; carries a letter as an answer.
        (unless (= 1 (length messages))
          (push (format "the journal holds %d assistant-messages, not three"
                        (length messages))
                failures-degenerate))
        (unless (and (= 1 (length messages))
                     (plist-get (car messages) :from-thinking)
                     (string-match-p "THE-FINAL-COMPOSITION"
                                     (plist-get (car messages) :payload)))
          (push "the final composition was not delivered from thinking"
                failures-degenerate))
        (unless (= 3 (length (yeah-check--records-of-type records
                                                          "stray-text")))
          (push "the stray tokens were not journaled as stray-text"
                failures-degenerate))
        (unless (and (= 1 (length finishes))
                     (plist-get (car finishes) :from-thinking))
          (push "the finish record does not name the delivery from thinking"
                failures-degenerate)))
      (ignore-errors (delete-directory root t)))
  (dolist (failure failures-degenerate)
    (message "degenerate-delivery: %s" failure))
  (setq failures (append failures failures-degenerate)))

  ;; The clean head of the last-resort delivery (wave i85): the raw tail
  ;; of the thinking begins with English meta-planning, and the tail
  ;; bound cuts the answer mid-word (the live session of 2026-12-11
  ;; delivered "Keep paragraphs tight... Write it." and the headless
  ;; word "обрано" ahead of the Russian report).  The cleaner delivers
  ;; from the last top-level markdown heading: the composed answer
  ;; titles itself.
  (let ((failures-clean nil))
    (let* ((root (make-temp-file "yeah-clean-head" t))
           (session (yeah-session-open "clean-head" root))
           (asks 0)
           (turn nil)
           (composition
            (concat "Keep paragraphs tight, vary lengths. Write it. "
                    "Final answer in Russian.\n\n"
                    "# Отчёт о самом себе\n\n"
                    (make-string 600 ?я)
                    " THE-FINAL-COMPOSITION "
                    (make-string 200 ?я))))
      (setq turn
            (yeah-turn-run
             session "answer the person"
             (lambda (_prompt callback)
               (setq asks (1+ asks))
               (funcall callback
                        (cons 'reasoning
                              (format "Composition %d: %s" asks composition)))
               (funcall callback
                        (list 'tool-call
                              (list (list :name "finish")
                                    (list "the answer was delivered as text")
                                    nil))))
             nil 60000 3))
      (yeah-check--wait turn)
      (let* ((records (yeah-session-records session))
             (messages (yeah-check--records-of-type records "assistant-message")))
        (unless (eq (yeah-turn-state turn) 'completed)
          (push (format "the run did not complete: %S"
                        (yeah-turn-state turn))
                failures-clean))
        (unless (and (= 1 (length messages))
                     (plist-get (car messages) :from-thinking)
                     (string-prefix-p "# Отчёт о самом себе"
                                      (plist-get (car messages) :payload)))
          (push "the delivered composition did not start at its heading"
                failures-clean))
        (unless (and (= 1 (length messages))
                     (not (string-match-p "Keep paragraphs tight"
                                          (plist-get (car messages)
                                                     :payload))))
          (push "the delivered composition carried the English planning"
                failures-clean)))
      (ignore-errors (delete-directory root t)))
    (dolist (failure failures-clean)
      (message "clean-head: %s" failure))
    (setq failures (append failures failures-clean)))

  (dolist (failure failures)
    (message "finish-delivery: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-run-that-finishes-without-words-delivers-its-thinking.el ends here.
