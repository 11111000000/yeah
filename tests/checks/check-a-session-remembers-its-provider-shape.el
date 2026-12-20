;;; check-a-session-remembers-its-provider-shape.el --- the ladder is walked once -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The live session of 2026-12-12 (session-2-de7533) paid for the same
;; discovery on every run, and wave i101 remembered the proof on the
;; whole session.  That memory was too broad: a session can change its
;; model during a fallback, and the proof of one model must not answer
;; for another.  Wave i116 keys the memory by the model that made it.
;;
;; Wave i101 gives the session the memory: the first delivery from
;; thinking proves the shape, the session remembers it on the session
;; object (no global carries it), and the next run of the same session
;; skips the ladder's asking -- a finish without words delivers the
;; composition at once, in one request.
;;
;; The check holds one session and two runs.  The first run walks the
;; ladder (two asks since wave i188: the truth, then the delivery --
;; the memory is earned at the first wordless finish, so the
;; synthesis demand has nothing left to teach); the second run
;; delivers on its first finish.  The control removes the memory and
;; the second run walks the ladder again.
;;
;; Exit codes: 0 -- the second run is one request long; 1 -- it paid
;; for the same discovery twice.

;;; Code:

(require 'cl-lib)
(require 'yeah-approval)
(require 'yeah-builtins)
(require 'yeah-session)
(require 'yeah-turn)

(defvar yeah-check--asks 0
  "How many times the fake model answered, over both runs.")

(defun yeah-check--composition (ask)
  "Return the composition the fake model writes on its ASK-th answer.
Every composition is new text; the compositions of the second and the
later answers carry THE-FINAL-COMPOSITION, the markers the check reads
in the two deliveries."
  (concat (make-string 600 (+ ?a ask -1))
          (if (>= ask 2) " THE-FINAL-COMPOSITION " (format " draft %d " ask))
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

(defun yeah-check--records-of-run (records run-id)
  "Return the records of RECORDS whose run_id is RUN-ID."
  (cl-remove-if-not
   (lambda (record)
     (equal run-id (plist-get record :run_id)))
   records))

(let ((failures nil))
  (let* ((root (make-temp-file "yeah-shape-memory" t))
         (session (yeah-session-open "shape-memory" root))
         (transport
          (lambda (_prompt callback)
            (setq yeah-check--asks (1+ yeah-check--asks))
            (funcall callback
                     (cons 'reasoning
                           (yeah-check--composition yeah-check--asks)))
            (funcall callback
                     (list 'tool-call
                           (list (list :name "finish")
                                 (list "the answer was delivered as text")
                                 nil)))))
         (answerer (lambda (request)
                     (or (yeah-approval-no-question-decision request)
                         (yeah-approval-policy-decision request))))
         (turn1 nil)
         (turn2 nil)
         (asks-after-first 0))
    (setq turn1 (yeah-turn-run session "answer the person" transport answerer 60000 3))
    (yeah-check--wait turn1)
    (setq asks-after-first yeah-check--asks)
    (setq turn2 (yeah-turn-run session "answer again" transport answerer 60000 3))
    (yeah-check--wait turn2)
    (let* ((records (yeah-session-records session))
           (messages (yeah-check--records-of-type records "assistant-message"))
           (nudges (yeah-check--records-of-type records "nudge"))
           (run1 (yeah-turn-id turn1))
           (run2 (yeah-turn-id turn2))
           (run2-nudges (yeah-check--records-of-run nudges run2))
           (bottom1 (cl-find-if
                     (lambda (r) (plist-get r :from-thinking))
                     (yeah-check--records-of-run messages run1)))
           (bottom2 (cl-find-if
                     (lambda (r) (plist-get r :from-thinking))
                     (yeah-check--records-of-run messages run2))))
      (unless (eq (yeah-turn-state turn1) 'completed)
        (push (format "the first run did not complete: %S" (yeah-turn-state turn1))
              failures))
      (unless (eq (yeah-turn-state turn2) 'completed)
        (push (format "the second run did not complete: %S" (yeah-turn-state turn2))
              failures))
      ;; The first run walks the ladder: the truth and the delivery
      ;; -- two asks since wave i188.
      (unless (= 2 asks-after-first)
        (push (format "the first run was answered %d times, not two"
                      asks-after-first)
              failures))
      (unless (and bottom1
                   (string-match-p "THE-FINAL-COMPOSITION"
                                   (or (plist-get bottom1 :payload) "")))
        (push "the first run did not deliver its composition" failures))
      ;; The second run is one request long: the session remembered.
      (unless (= 3 yeah-check--asks)
        (push (format "the second run was answered %d times, not one"
                      (1- yeah-check--asks))
              failures))
      (unless (null run2-nudges)
        (push (format "the second run paid %d nudges the memory owed it"
                      (length run2-nudges))
              failures))
      (unless (and bottom2
                   (string-match-p "THE-FINAL-COMPOSITION"
                                   (or (plist-get bottom2 :payload) "")))
        (push "the second run did not deliver its composition" failures))
      ;; The memory lives on the session, not in a global, and it is
      ;; keyed by the model that proved it.
      (unless (listp (plist-get session :delivery-shape-thinking))
        (push "the session holds no model-keyed shape memory" failures))
      ;; A direct boundary: the proof of one model must not speak for
      ;; another model of the same session.
      (let ((model-turn (yeah-turn--make :session session :id "model-key"))
            (model-root (make-temp-file "yeah-shape-model-key" t)))
        (unwind-protect
            (progn
              (setf (yeah-turn-session model-turn) session)
              (setf (yeah-turn-request-model model-turn) "model-alpha")
              (yeah-turn--remember-provider-shape model-turn)
              (unless (yeah-turn--provider-shape-known-p model-turn)
                (push "the model that proved the shape does not remember it"
                      failures))
              (setf (yeah-turn-request-model model-turn) "model-beta")
              (when (yeah-turn--provider-shape-known-p model-turn)
                (push "the proof of model-alpha answered for model-beta"
                      failures)))
          (ignore-errors (delete-directory model-root t))))
      ;; A reported leak is newer than the shape memory: clear it.
      (let ((leak-turn (yeah-turn--make :session session :id "shape-leak"))
            (prompt "Будто бы часть размышлений попала в ответ"))
        (setf (yeah-turn-session leak-turn) session)
        (setf (yeah-turn-request-model leak-turn) "model-alpha")
        (yeah-turn--remember-provider-shape leak-turn)
        (unless (yeah-turn--provider-shape-known-p leak-turn)
          (push "the fixture did not hold the shape proof before the report"
                failures))
        (when (yeah-turn--user-reports-thinking-leak-p prompt)
          (yeah-turn--forget-provider-shape leak-turn))
        (when (yeah-turn--provider-shape-known-p leak-turn)
          (push "the run after a reported leak reused the old shape proof"
                failures))))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "shape-memory: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-session-remembers-its-provider-shape.el ends here.
