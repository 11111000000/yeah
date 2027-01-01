;;; live-task-driver.el --- one live task, held until the chain settles -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The batch road of an unattended task: open a live session rooted at
;; YEAH_LIVE_CWD, hand it the task of YEAH_LIVE_TASK_FILE, and HOLD
;; until the chain of micro-runs settles.  A run that ends
;; `handed-off' is followed by the micro-run the controller queues by
;; itself (lib/yeah-control.el, wave i119); a driver that walks away
;; after the first turn cancels that micro-run.  The live road of
;; 2026-12-31 walked away 33 times: 33 of 33 continuations died with
;; the process and three journals were marked `session-orphaned'.
;; This driver is the hold that road needs; the kernel side is held by
;; tests/checks/check-handoff-continuation.el, this file by
;; tests/checks/check-the-live-driver-holds-the-chain.el.
;;
;; Configuration (environment):
;;   YEAH_LIVE_KEY        the provider key (required; YEAH_TEST_KEY is
;;                        the fallback name the live env files set)
;;   YEAH_LIVE_NAME       the session id (required)
;;   YEAH_LIVE_TASK_FILE  the file that holds the task (required)
;;   YEAH_LIVE_CWD        the worktree the session works in (default pwd)
;;   YEAH_LIVE_HOST / YEAH_LIVE_ENDPOINT / YEAH_LIVE_MODEL
;;                        the provider (YEAH_TEST_* are the fallback
;;                        names; defaults api.z.ai,
;;                        /api/paas/v4/chat/completions, glm-5.3-flash)
;;   YEAH_LIVE_BUDGET     the output budget of a run
;;                        (yeah-turn-default-max-output), in tokens
;;   YEAH_LIVE_TIMEOUT    the deadline of the whole chain, in seconds
;;
;; Exit codes: 0 -- the chain ended `completed'; 1 -- it ended any
;; other way; 2 -- the wire or the arguments failed; 3 -- the deadline
;; passed (unknown is never pass).

;;; Code:

(require 'cl-lib)
(require 'yeah-control)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defvar live-task-driver--control nil
  "The controller of the running task, for a check to hold a handle on.")

(defun live-task-driver--session-root (root)
  "Return the durable session directory of the repository at ROOT."
  (let* ((hash (secure-hash 'sha256
                             (encode-coding-string (file-truename root)
                                                   'utf-8)))
         (base (or (getenv "XDG_DATA_HOME")
                   (expand-file-name ".local/share/" (getenv "HOME")))))
    (make-directory (expand-file-name (format "yeah/projects/%s/" hash) base) t)
    (expand-file-name (format "yeah/projects/%s/" hash) base)))

(defun live-task-driver--as-symbol (value)
  "Return VALUE as a symbol, whether the record kept a string or one."
  (if (stringp value) (intern value) value))

(defun live-task-driver--last-turn-end (session)
  "Return the last `turn-end' record of SESSION, or nil.
The type of a record is a fact the journal spells both ways: the
in-memory list keeps the symbol, the file keeps the string."
  (car (cl-remove-if-not
        (lambda (record)
          (equal (format "%s" (plist-get record :type)) "turn-end"))
        (yeah-session-records session))))

(defun live-task-driver--wait-chain (control session deadline)
  "Wait for the chain of CONTROL to settle by DEADLINE.
Return the state symbol of the last terminal turn.  A handed-off run
is held through its continuation, and a turn the kernel superseded
(the nudge that re-asks a words-only answer) is held as well; a chain
the limit stops, or one whose runs fail, ends the wait with that
state named.  Five seconds of true idleness before the first turn
names a run that never started."
  (let ((seen 0) (state nil) (quiet nil))
    (catch 'settled
      (while (< (float-time) deadline)
        (let* ((last (car (last (cl-remove-if-not
                                 (lambda (record)
                                   (equal (format "%s" (plist-get record :type))
                                          "turn-end"))
                                 (yeah-session-records session)))))
               (now (float-time))
               (busy (or (yeah-control-active-turn control)
                         (/= 0 (length (yeah-control-pending control))))))
          (when (and last (/= (plist-get last :id) seen))
            (setq seen (plist-get last :id)
                  state (live-task-driver--as-symbol
                         (plist-get last :state))
                  quiet nil)
            (princ (format "TURN state=%s\n" state))
            (unless (memq state '(handed-off superseded))
              (throw 'settled state)))
          (cond
           (busy (setq quiet nil))
           ((memq state '(nil handed-off superseded))
            (setq quiet (or quiet now))
            (when (> (- now quiet) 5)
              (throw 'settled state)))))
        (accept-process-output nil 0.2)))
    state))

(defun live-task-driver--summary (name task start state)
  "Print the summary line of the chain that ended STATE."
  (princ (format "SUMMARY session=%s state=%s wall=%.0fs task=%d chars\n"
                 name (or state "unknown")
                 (- (float-time) start) (length task))))

(defun live-task-driver--backend (key host endpoint model)
  "Build the gptel backend of the live road from KEY, HOST, ENDPOINT, MODEL."
  (require 'gptel)
  (require 'gptel-openai)
  (require 'yeah-gptel)
  (setq gptel-backend
        (gptel-make-openai "yeah-live-task"
          :host (or host "api.z.ai")
          :endpoint (or endpoint "/api/paas/v4/chat/completions")
          :key key
          :models (list (intern (or model "glm-5.3-flash")))))
  (setq gptel-model (intern (or model "glm-5.3-flash"))))

(cl-defun live-task-driver--run (&key name session-root cwd task
                                        transport budget timeout)
  "Run one live task NAME rooted at SESSION-ROOT and CWD.
Return the plist (:exit CODE :state STATE :journal PATH).  TRANSPORT
overrides the provider, for a check; BUDGET bounds the output tokens
of a run; TIMEOUT bounds the whole chain.  Every registered tool is
allowed: the road of an unattended task answers its own permissions,
the way `scripts/agent-task.el' does over the wire."
  (let* ((start (float-time))
         (deadline (+ start (or timeout 3600)))
         (session (yeah-session-open name session-root))
         (tools (yeah-tools-names)))
    (dolist (tool tools)
      (yeah-perm-rules-add (yeah-perm-rule-make tool "*" 'allow)))
    (setq live-task-driver--control
          (yeah-control-new
           session
           (or transport
               (lambda (prompt callback)
                 (yeah-gptel-request
                  prompt
                  callback
                  :system (format "You are the Yeah agent itself, working in its own git worktree of the Yeah repository at %s. You have tools: %s. Act with the tools; do not narrate the work instead of it."
                                  (file-truename cwd)
                                  (string-join tools ", ")))))))
    (let ((yeah-turn-default-max-output
           (or budget yeah-turn-default-max-output)))
      ;; A nil return of `yeah-control-ask' names two things: the work
      ;; that finished synchronously, and the run that never started.
      ;; The journal tells the two apart.
      (yeah-control-ask live-task-driver--control task)
      (let ((state (live-task-driver--wait-chain
                    live-task-driver--control session deadline)))
        (live-task-driver--summary name task start state)
        (princ (format "JOURNAL %s\n" (plist-get session :path)))
        (list :exit (cond
                     ((eq state 'completed) 0)
                     ((null state)
                      (if (live-task-driver--last-turn-end session) 3 2))
                     (t 1))
              :state state
              :journal (plist-get session :path))))))

(defun live-task-driver--env (name fallback)
  "Return the environment value of NAME, or of FALLBACK, or nil."
  (or (getenv name) (and fallback (getenv fallback))))

(defun live-task-driver--main ()
  "Read the environment, run one task, return the exit code."
  (let* ((key (live-task-driver--env "YEAH_LIVE_KEY" "YEAH_TEST_KEY"))
         (name (getenv "YEAH_LIVE_NAME"))
         (task-file (getenv "YEAH_LIVE_TASK_FILE"))
         (cwd (or (getenv "YEAH_LIVE_CWD") default-directory))
         (host (live-task-driver--env "YEAH_LIVE_HOST" "YEAH_TEST_HOST"))
         (endpoint (live-task-driver--env "YEAH_LIVE_ENDPOINT"
                                          "YEAH_TEST_ENDPOINT"))
         (model (live-task-driver--env "YEAH_LIVE_MODEL" "YEAH_TEST_MODEL"))
         (budget (and (getenv "YEAH_LIVE_BUDGET")
                      (string-to-number (getenv "YEAH_LIVE_BUDGET"))))
         (timeout (and (getenv "YEAH_LIVE_TIMEOUT")
                       (string-to-number (getenv "YEAH_LIVE_TIMEOUT"))))
         (task (and task-file
                    (with-temp-buffer
                      (insert-file-contents task-file)
                      (buffer-string)))))
    (princ (format "LIVE-DRIVER pid=%s session=%s cwd=%s budget=%s timeout=%s model=%s\n"
                   (emacs-pid) name cwd budget timeout model))
    (cond
     ((not (and key (> (length key) 0)))
      (princ "live-task-driver: no key (YEAH_LIVE_KEY or YEAH_TEST_KEY)\n")
      2)
     ((not (and name (> (length name) 0)))
      (princ "live-task-driver: no session name (YEAH_LIVE_NAME)\n")
      2)
     ((not (and task (> (length task) 0)))
      (princ "live-task-driver: no task file (YEAH_LIVE_TASK_FILE)\n")
      2)
     (t
      (live-task-driver--backend key host endpoint model)
      (let ((result (live-task-driver--run
                     :name name
                     :session-root (live-task-driver--session-root cwd)
                     :cwd cwd
                     :task task
                     :budget budget
                     :timeout timeout)))
        (plist-get result :exit))))))

(when noninteractive
  (message "live-task-driver: loaded pid=%s task-file=%s"
           (emacs-pid) (getenv "YEAH_LIVE_TASK_FILE")))
(when (and noninteractive (getenv "YEAH_LIVE_TASK_FILE"))
  (kill-emacs (or (live-task-driver--main) 0)))

(provide 'live-task-driver)
;;; live-task-driver.el ends here
