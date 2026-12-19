;;; check-every-ask-closes-the-turn-it-replaces.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; Every ask after the first of a run -- the nudge that re-enters the
;; model -- opens a new turn, and the turn it abandoned never ended:
;; the journal of the live session of 2026-12-19 (session-2-e97ee3,
;; 07:25 UTC) holds turn-1 and turn-2 opened by nudges with no
;; turn-end of their own; only turn-3, the one that completed, ended.
;; A reader of that journal answers "running" for the dead turns
;; forever, and the tracker of the last unclosed turn cannot even see
;; them: each new turn-start overwrites the one before it.
;;
;; The ask that follows an ask now closes the turn it replaces: the
;; journal gains a `turn-end' of state `superseded' for the abandoned
;; turn before the new turn-start, and no turn of a finished run
;; reads as running.
;;
;; The model here is a FAKE: the first answer is empty -- the answer
;; the nudge of the live session answered -- and the second answer is
;; an error that ends the run.  No network is touched, no tools are
;; called.  The wait of the check is bounded.
;;
;; Exit codes: 0 -- every ask closes the turn it replaces; 1 -- it
;; does not; 2 -- the tree is not where we think.

;;; Code:

(require 'cl-lib)
(require 'yeah-session)
(require 'yeah-turn)

(defconst yeah-check-superseded--wait-limit 15
  "Seconds the check waits for the run to end.")

(defvar yeah-check-superseded--asks 0
  "The number of asks the fake transport of this check has seen.
A defvar, not a closed-over parameter: the re-entrant ask of the
nudge must see and change the counter of the check, and a closed-over
number answers only the leg that made it.")

(defun yeah-check-superseded--transport (_prompt callback)
  "Transport that answers empty first and fails the run second.
The empty answer is the one the live session gave: it fires the nudge
of the empty message, the nudge re-enters the model, and the second
ask ends the run with an error -- the road the run takes when the
provider fails it."
  (setq yeah-check-superseded--asks
        (1+ yeah-check-superseded--asks))
  (if (= yeah-check-superseded--asks 1)
      (funcall callback "" (list :yeah-model "fake"))
    (funcall callback (cons 'error "the second answer ends the run")
             (list :yeah-model "fake"))))

(defun yeah-check-superseded--wait (turn)
  "Wait until TURN is done, or the limit of the check passes."
  (let ((deadline (+ (float-time) yeah-check-superseded--wait-limit)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))
    (yeah-turn-done turn)))

(defun yeah-check-superseded--record (records type turn)
  "Return the first record of TYPE named TURN in RECORDS, or nil."
  (cl-find-if (lambda (record)
                (and (equal type (plist-get record :type))
                     (equal turn (plist-get record :turn_id))))
              records))

(defun yeah-check-superseded--position (records record)
  "Return the index of RECORD in RECORDS, or nil when absent."
  (cl-position record records))

(condition-case err
    (let* ((root (make-temp-file "yeah-superseded" t))
           (session (yeah-session-open "superseded" root))
           (failures nil)
           (turn nil)
           (records nil))
      (unless (locate-library "yeah-turn")
        (kill-emacs 2))
      (setq yeah-check-superseded--asks 0)
      (setq turn (yeah-turn-run session "start"
                                #'yeah-check-superseded--transport))
      (unless (yeah-check-superseded--wait turn)
        (push "the run did not end inside the bound of the check" failures))
      (setq records (yeah-session-records session))
      (let* ((starts (cl-remove-if-not
                      (lambda (record)
                        (equal "turn-start" (plist-get record :type)))
                      records))
             (first-start (nth 0 starts))
             (second-start (nth 1 starts))
             (first-id (and first-start (plist-get first-start :turn_id)))
             (first-end (and first-id
                             (yeah-check-superseded--record
                              records "turn-end" first-id))))
        (unless first-start
          (push "the journal holds no turn-start of the first turn" failures))
        (unless first-end
          (push "the first turn has no turn-end: the ask that replaced it left it open"
                failures))
        (when (and first-end (not (equal "superseded"
                                         (plist-get first-end :state))))
          (push (format "the first turn ends with state %S, not superseded"
                        (plist-get first-end :state))
                failures))
        (unless second-start
          (push "the journal holds no turn-start of the second turn" failures))
        (when (and first-end second-start
                   (> (yeah-check-superseded--position records first-end)
                      (yeah-check-superseded--position records second-start)))
          (push "the superseded turn-end lands after the turn-start it must precede"
                failures)))
      ;; A finished run leaves no open turn: the reader of the journal
      ;; must not answer running for a turn that ended.
      (let ((open (yeah-session--last-unclosed-turn
                   (yeah-session--lines
                    (yeah-session--read-file
                     (plist-get session :path))))))
        (when open
          (push (format "the finished run still reads a turn as open: %s"
                        open)
                failures)))
      (dolist (failure failures)
        (message "FAIL: %s" failure))
      (ignore-errors (delete-directory root t))
      (kill-emacs (if failures 1 0)))
  (error
   (message "check-every-ask-closes-the-turn-it-replaces: %S" err)
   (kill-emacs 1)))

;;; check-every-ask-closes-the-turn-it-replaces.el ends here
