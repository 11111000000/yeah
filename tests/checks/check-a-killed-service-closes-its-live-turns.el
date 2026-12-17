;;; check-a-killed-service-closes-its-live-turns.el --- a kill closes the turn -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The service of 2026-12-09 17:08 died mid-turn by the merge's pkill,
;; and its journal held four turn-starts against three turn-ends: the
;; reader replaying the file could not tell the dead turn from a live
;; one, and the 7,290 output tokens of the answer were lost without a
;; word.  A kill closes the turn it kills.
;;
;; Checked here, on a live turn whose transport never answers:
;;
;; 1. The kill writes a turn-end of state "aborted" with a reason.
;; 2. The aborted turn-end names the turn_id the turn-start named.
;; 3. The aborted turn-end lands before the service-exit: the
;;    chronology of the wire is the chronology of the journal.
;;
;; Exit codes: 0 -- the kill closes the turn; 1 -- it does not.

;;; Code:

;; The check runs in the copy of the method (2026-12-17): the copy
;; carries no YEAH_ACP_CLIENT_ID, so the client field of the
;; service-exit record stays absent here -- the client-id claim holds
;; its own record for that.

(require 'cl-lib)
(require 'yeah-session)
(require 'yeah-acp)
(require 'yeah-control)
(require 'yeah-turn)

(defun yeah-check--kill-records-of-type (records type)
  "Return the records of TYPE in RECORDS."
  (cl-remove-if-not (lambda (record)
                      (equal type (plist-get record :type)))
                    records))

(let* ((root (make-temp-file "yeah-killturn-" t))
       (yeah-data-home root)
       (session (yeah-session-open "session-2-killturn" root))
       (control (yeah-control-new session)))
  (unwind-protect
      (let ((turn (progn
                    (puthash "conn-1" (list :session session :control control)
                             yeah-acp--sessions)
                    (yeah-turn-run session "the prompt of a live run"
                                   (lambda (_prompt _callback) nil)
                                   nil 60000 3 nil nil nil nil nil))))
        ;; The controller owns the turn the wire started: the live-turn
        ;; reader of the kill finds it through the control.
        (setf (yeah-control-active-turn control) turn)
        ;; A beat for the loop to write the turn-start.
        (accept-process-output nil 0.2)
        ;; The signal lands: the hook of death closes the turn and
        ;; names the kill.
        (yeah-acp--announce-killed-exit)
        (let* ((records (yeah-session-records session))
               (turn-ends (yeah-check--kill-records-of-type records "turn-end"))
               (aborts (cl-remove-if-not
                        (lambda (record)
                          (equal (plist-get record :state) "aborted"))
                        turn-ends))
               (exits (yeah-check--kill-records-of-type records "service-exit"))
               (expected-id (format "%s-turn-%d" (yeah-turn-id turn)
                                    (max 1 (yeah-turn-turns turn))))
               (abort (car aborts))
               (failures nil))
          (unless (null (yeah-turn-done turn))
            (push "the turn finished by itself before the kill" failures))
          (unless (= (length aborts) 1)
            (push (format "the kill wrote %d aborted turn-ends, not one"
                          (length aborts))
                  failures))
          (unless (and abort (equal (plist-get abort :turn_id) expected-id))
            (push (format "the aborted turn-end names %S, the turn-start named %S"
                          (and abort (plist-get abort :turn_id)) expected-id)
                  failures))
          (unless (and abort (plist-get abort :reason))
            (push "the aborted turn-end carries no reason" failures))
          (unless (= (length exits) 1)
            (push (format "the kill wrote %d service-exits, not one"
                          (length exits))
                  failures))
          (unless (and (car exits)
                       (string-prefix-p "killed:" (or (plist-get (car exits) :reason) "")))
            (push (format "the exit does not name the kill: %S"
                          (and (car exits) (plist-get (car exits) :reason)))
                  failures))
          (unless (and abort (car exits)
                       (< (plist-get abort :id) (plist-get (car exits) :id)))
            (push "the aborted turn-end does not precede the service-exit"
                  failures))
          (dolist (failure failures)
            (message "kill-closes-turn: %s" failure))
          (if failures
              (kill-emacs 1)
            (kill-emacs 0))))
    (yeah-acp--reset-for-test)
    (delete-directory root t)))

;;; check-a-killed-service-closes-its-live-turns.el ends here
