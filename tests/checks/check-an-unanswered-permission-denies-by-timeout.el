;;; check-an-unanswered-permission-denies-by-timeout.el --- no client, no hold -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The clientless session of 2026-12-19 asked a permission question at
;// 07:03:21 UTC and hung forever: nobody held the other end, and the
;; kernel held the turn still for an answer that would never come.
;; The fix is a bound (wave i178): a question the client does not
;; answer within `yeah-acp-permission-timeout-seconds' is denied by
;; the timeout -- denied, never allowed -- and the turn reads the
;// refusal the way it reads any answer.
;//
;; Checked here on the fake wire:
;//
;; 1. the question rides the wire once, as session/request_permission;
;; 2. the client stays silent: within the bound the pending question
;;    is denied -- the deferred answer resolves to a deny whose reason
;;    names the timeout, and the pending table drops the id;
;; 3. a client answer that arrives after the denial is dropped
;;    quietly, without an error;
;; 4. a bound of zero arms nothing: the question waits, unanswered,
;;    and the check fails it by its own bounded wait -- not by hanging.
;;
;; Control: the sed that disables the arming
;;   sed -i 's/(when (> bound 0)/(when nil/' lib/yeah-acp.el
;; leaves scenario 1 hanging past the bounded wait of the check, and
;; the check turns red.
;//
;; Exit codes: 0 -- the timeout denies, the silence holds, the late
;; answer is dropped; 1 -- the contract broke.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-acp)
(require 'yeah-control)
(require 'yeah-session)
(require 'yeah-turn)

(defconst yeah-check-pt--bound 2
  "The bound the scenarios arm, in seconds.")

(defconst yeah-check-pt--wait-limit 15
  "Seconds the check waits for the denial.  The check must end by
this bound -- not hang.")

(defvar yeah-check-pt--emitted nil
  "The JSON lines the fake output captured.")

(defvar yeah-check-pt--resumes nil
  "The decisions the deferred answers carried.")

(defun yeah-check-pt--wait-for-resume ()
  "Wait until the denial resolves, or the bound of the check passes.
Return non-nil when a resume happened."
  (let ((deadline (+ (float-time) yeah-check-pt--wait-limit)))
    (while (and (null yeah-check-pt--resumes)
                (< (float-time) deadline))
      (accept-process-output nil 0.02))
    yeah-check-pt--resumes))

(defun yeah-check-pt--wait-quiet (seconds)
  "Wait SECONDS of wall clock with the event loop pumping."
  (let ((deadline (+ (float-time) seconds)))
    (while (< (float-time) deadline)
      (accept-process-output nil 0.02))))

(defun yeah-check-pt--scenario (timeout-seconds)
  "Ask one permission question with TIMEOUT-SECONDS armed.
Return (turn state) of the ask, with the fake output capturing the
wire and the resume collecting the deferred answers."
  (let* ((root (make-temp-file "yeah-pt-" t))
         (session (yeah-session-open "pt" root))
         (turn (yeah-turn--make :id "pt-turn" :session session))
         (pending (make-hash-table :test #'equal)))
    (setf (yeah-turn-state turn) 'awaiting-user-permission)
    (setf (yeah-turn-pending-permissions turn) pending)
    (let* ((control (yeah-control-new session))
           (state (list :id "s-pt"
                        :session session
                        :cwd root
                        :mode "build"
                        :workspace-trust t
                        :rules nil
                        :mcp-tools nil
                        :mcp-servers nil
                        :control control)))
      (puthash "s-pt" state yeah-acp--sessions)
      ;; The active turn of the controller is the turn that waits:
      ;; the denial reaches the turn that asked, the way the wire
      ;; delivers a client answer.
      (setf (yeah-control-active-turn control) turn)
      (let ((answerer (yeah-acp--client-answerer
                       "s-pt"
                       (lambda (line)
                         (push line yeah-check-pt--emitted))))
            (yeah-acp-permission-timeout-seconds timeout-seconds))
        (funcall answerer
                 (list :action "bash"
                       :resource "/tmp/yeah-pt-outside"
                       :args '(:path "x")))
        ;; The id of the question is the client names it, not one the
        ;; check chose: read it off the wire and register the resume
        ;; under it, before the armed bound fires.
        (let* ((wire (car (last yeah-check-pt--emitted)))
               (request-id (and (stringp wire)
                                (plist-get (json-parse-string
                                            wire :object-type 'plist)
                                           :id))))
          (puthash request-id
                   (lambda (decision)
                     (push decision yeah-check-pt--resumes))
                   (yeah-turn-pending-permissions turn))
          (list turn state root request-id))))))

(let ((failures nil))
  ;; Scenario 1: the bound denies the unanswered question.
  (let* ((yeah-check-pt--emitted nil)
         (yeah-check-pt--resumes nil)
         (result (yeah-check-pt--scenario yeah-check-pt--bound))
         (turn (nth 0 result))
         (request-id (nth 3 result))
         (wire (and yeah-check-pt--emitted
                    (car (last yeah-check-pt--emitted)))))
    (unless (and (stringp wire)
                 (string-match-p "session/request_permission" wire))
      (push "the question did not ride the wire" failures))
    (let ((resume (car (last (yeah-check-pt--wait-for-resume)))))
      (unless resume
        (push (format "no denial within %d seconds" yeah-check-pt--wait-limit)
              failures))
      (when resume
        (unless (eq (plist-get resume :effect) :deny)
          (push "the timeout answered something other than a deny" failures))
        (unless (string-match-p "permission timeout"
                                (or (plist-get resume :reason) ""))
          (push (format "the denial does not name the timeout: %S"
                        (plist-get resume :reason))
                failures)))
      (unless (zerop (hash-table-count yeah-acp--pending-permissions))
        (push "the pending table still holds the answered question"
              failures))
      ;; Scenario 3: the late client answer is dropped quietly.
      (let ((late (yeah-acp--route-response
                   (list :id request-id
                         :result (list :outcome
                                       (list :outcome "cancelled"))))))
        (unless (null late)
          (push "a late answer after the denial was not dropped" failures)))
      (unless (= 1 (length yeah-check-pt--resumes))
        (push (format "the denial resolved %d resumes, not one"
                      (length yeah-check-pt--resumes))
              failures))
      (remhash "s-pt" yeah-acp--sessions)
      (ignore-errors (delete-directory root t t))))
  ;; Scenario 2: a bound of zero arms nothing, and the question waits.
  (let* ((yeah-check-pt--emitted nil)
         (yeah-check-pt--resumes nil)
         (result (yeah-check-pt--scenario 0))
         (root2 (nth 2 result)))
    (yeah-check-pt--wait-quiet 3)
    (unless (> (hash-table-count yeah-acp--pending-permissions) 0)
      (push "a zero bound armed a denial anyway" failures))
    (when yeah-check-pt--resumes
      (push "a zero bound denied the question" failures))
    (remhash "s-pt" yeah-acp--sessions)
    (ignore-errors (delete-directory root2 t)))
  (dolist (failure failures)
    (message "permission-timeout: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-an-unanswered-permission-denies-by-timeout.el ends here
