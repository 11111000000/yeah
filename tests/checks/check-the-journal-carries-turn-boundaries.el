;;; check-the-journal-carries-turn-boundaries.el --- turn boundaries in the journal -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The journal of a run names its boundaries.  A reader of the log -- a
;; person, an agent, the session review -- sees turn-start when the run
;; began, turn-end with the final state where it ended, and one
;; usage-summary with the tokens the run spent, without summing records
;; by hand.  The defect this check hunts: the boundaries had to be
;; reconstructed from turn ids and the finish record, and the cost of a
;; run was a sum someone ran as a script.
;;
;; The check drives a real run of the kernel with a bare transport on a
;; real session file, and proves four things: the journal holds one
;; turn-start and one turn-end; the turn ids of the boundaries are the
;; id of the run's turn; the turn-end carries the final state; and the
;; usage-summary carries the sums of the usage records of the run.
;;
;; Exit codes: 0 -- the journal carries the boundaries and the summary;
;; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-session)
(require 'yeah-turn)

(defun yeah-check--boundaries-records-of-type (session type)
  "Return the records of SESSION whose type is TYPE."
  (cl-remove-if-not
   (lambda (r) (equal (plist-get r :type) type))
   (yeah-session-records session)))

(let* ((root (make-temp-file "yeah-boundaries-check" t))
       (session (yeah-session-open "boundaries-check" root))
       (failures nil)
       (turn (yeah-turn-run
              session "probe the boundaries"
              (lambda (_prompt callback)
                (funcall callback "the answer of the probe"))
              nil nil 0))
       (records (yeah-session-records session))
       (starts (yeah-check--boundaries-records-of-type session "turn-start"))
       (ends (yeah-check--boundaries-records-of-type session "turn-end"))
       (summaries (yeah-check--boundaries-records-of-type session "usage-summary"))
       (usages (yeah-check--boundaries-records-of-type session "usage")))
  (unless (eq 'completed (yeah-turn-state turn))
    (push (format "the run ended in the state %S, not completed"
                  (yeah-turn-state turn))
          failures))
  (unless (= (length starts) 1)
    (push (format "the journal holds %d turn-start records, not one" (length starts))
          failures))
  (unless (= (length ends) 1)
    (push (format "the journal holds %d turn-end records, not one" (length ends))
          failures))
  (unless (= (length summaries) 1)
    (push (format "the journal holds %d usage-summary records, not one"
                  (length summaries))
          failures))
  (when (and (= 1 (length starts)) (= 1 (length ends)) (= 1 (length summaries)))
    (let ((turn-id (format "%s-turn-1" (yeah-turn-id turn))))
      (unless (equal (plist-get (car starts) :turn_id) turn-id)
        (push "the turn-start does not carry the turn id of the run" failures))
      (unless (equal (plist-get (car ends) :turn_id) turn-id)
        (push "the turn-end does not carry the turn id of the run" failures))
      ;; the state travels as its name (wave 175): the record is JSON,
      ;; and a symbol is not JSON
      (unless (equal (plist-get (car ends) :state) "completed")
        (push (format "the turn-end carries the state %S, not the string \"completed\""
                      (plist-get (car ends) :state))
              failures))
      (unless (equal (plist-get (car summaries) :turn_id) turn-id)
        (push "the usage-summary does not carry the turn id of the run" failures))
      (let ((sum-in (cl-reduce #'+ (mapcar (lambda (u) (or (plist-get u :input) 0)) usages)))
            (sum-out (cl-reduce #'+ (mapcar (lambda (u) (or (plist-get u :output) 0)) usages))))
        (unless (= (plist-get (car summaries) :input) sum-in)
          (push (format "the usage-summary carries input %S, the usage records sum to %S"
                        (plist-get (car summaries) :input) sum-in)
                failures))
        (unless (= (plist-get (car summaries) :output) sum-out)
          (push (format "the usage-summary carries output %S, the usage records sum to %S"
                        (plist-get (car summaries) :output) sum-out)
                failures))))
    ;; the boundaries frame the run: turn-start opens it, and the pair
    ;; turn-end + usage-summary closes the journal
    (let ((start-pos (cl-position "turn-start" records
                                  :key (lambda (r) (plist-get r :type))
                                  :test #'equal))
          (end-pos (cl-position "turn-end" records
                                :key (lambda (r) (plist-get r :type))
                                :test #'equal)))
      (unless (and start-pos end-pos)
        (push "the boundaries are not in the journal at all" failures))
      (when (and start-pos end-pos)
        (unless (< start-pos end-pos)
          (push "the turn-end comes before the turn-start" failures))
        (unless (= end-pos (- (length records) 2))
          (push "the boundaries do not close the journal" failures)))))
  (dolist (failure failures)
    (message "boundaries: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-journal-carries-turn-boundaries.el ends here
