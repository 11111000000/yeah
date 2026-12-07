;;; live-first-through-yeah.el --- the first wave made through Yeah -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The fixed point of the project is the goal E of docs/GOALS-2026-11.md:
;; a session of Yeah develops Yeah, and the share of the waves made
;; through the kernel is the measure of it (`scripts/fixed-point-share',
;; 0 of 7 on the morning of 2026-12-07).  This check is the first step
;; of that goal, and it is deliberately small: it gives the harness a
;; real task in the repository of Yeah itself, with its own tools --
;; read, edit, bash, finish -- and the journal of the session is the
;; evidence of the work.
;;
;; The task is real, and the runs of the day found it: the live check of
;; the model call, `tests/live/live-model-call.el', hardcodes the
;; endpoint of the provider ("/v1/chat/completions"), so against a
;; provider whose OpenAI-compatible endpoint lives under another path
;; (api.z.ai serves /api/paas/v4/chat/completions) the check answers
;; HTTP 404.  The task of the session: make the check read
;; YEAH_TEST_ENDPOINT from the environment, and verify the change by
;; running the check itself.
;;
;; The configuration comes from the environment, so that no key is ever
;; written into this repository:
;;
;;   YEAH_TEST_KEY       the API key; without it the check skips
;;   YEAH_TEST_HOST      the API host, for example api.z.ai
;;   YEAH_TEST_ENDPOINT  the chat endpoint of the provider
;;   YEAH_TEST_MODEL     the model
;;
;; The journal of the session lives in the data home of the project
;; (under `~/.local/share/yeah/projects/<hash>/sessions/'), where the
;; product itself puts the sessions of a project: it is the evidence of
;; the wave, and it is not part of the repository.
;;
;; Exit codes: 0 — the wave was made through Yeah; 1 — it was not.

;;; Code:

(require 'gptel)
(require 'gptel-openai)
(require 'yeah-control)
(require 'yeah-gptel)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-turn)

(defconst yeah-first--tools '("read" "glob" "grep" "edit" "write" "bash"
                              "elisp-check" "introspect"
                              "git_status" "git_diff")
  "The tools the task is allowed to use.
The git review tools are read-only, and the first run of this check
found the shape the hard way: the model finished the work, verified it,
and then asked for `git_status' to see what it had changed -- the ask
was never answered in batch, the budget of the refusals was spent, and
a run whose work was done ended failed.  The review tools of the work
belong to the tools of the task.")

(defun yeah-first--root ()
  "Return the absolute root of this repository.
The name is truename'd on purpose: the tools of the kernel accept an
abbreviated name and expand it themselves, but a shell that receives a
quoted `~' does not expand it, and the first run of this check found
that the hard way."
  (file-truename
   (or (locate-dominating-file (or load-file-name buffer-file-name
                                    default-directory)
                               "spec.json")
       default-directory)))

(defun yeah-first--session-root (root)
  "Return the durable session directory of the repository at ROOT.
The formula is the formula of `yeah-product-session-root': the data home
of Yeah, the project directory named by the hash of its root.  The
product itself is not required here, because this check runs in batch."
  (let* ((true-root (file-truename root))
         (hash (secure-hash 'sha256 (encode-coding-string true-root 'utf-8)))
         (base (or (getenv "XDG_DATA_HOME")
                   (expand-file-name ".local/share/" (getenv "HOME"))))
         (directory (expand-file-name
                     (format "yeah/projects/%s/" hash) base)))
    (make-directory directory t)
    directory))

(defun yeah-first--wait (turn &optional timeout)
  "Wait for TURN to reach a terminal state and return that state."
  (let ((deadline (+ (float-time) (or timeout 600))))
    (while (and (not (yeah-turn-done turn)) (< (float-time) deadline))
      (accept-process-output nil 0.2))
    (yeah-turn-state turn)))

(defun yeah-first--endpoint-read-p (file)
  "Return whether FILE reads its endpoint from YEAH_TEST_ENDPOINT."
  (with-temp-buffer
    (insert-file-contents file)
    (string-match-p "YEAH_TEST_ENDPOINT" (buffer-string))))

(defun yeah-first--live-check (root)
  "Run the live check of the model call in ROOT.
Return (EXIT . OUTPUT): the exit status of the check and what it printed."
  (let* ((emacs (or (getenv "EMACS") "emacs"))
         (gptel (file-name-directory (locate-library "gptel")))
         (command (format
                   "cd %s && %s -Q --batch -L lib -L . -L %s -l tests/live/live-model-call.el"
                   (shell-quote-argument root)
                   (shell-quote-argument emacs)
                   (shell-quote-argument gptel)))
         (buffer (generate-new-buffer " *yeah-first-check*")))
    (with-current-buffer buffer
      (let ((process (make-process :name "yeah-first-check"
                                   :buffer buffer
                                   :command (list "sh" "-c" command)
                                   :connection-type 'pipe
                                   :noquery t)))
        (let ((waited 0))
          (while (and (process-live-p process) (< waited 1800))
            (accept-process-output process 0.1)
            (setq waited (1+ waited))))
        (cons (if (process-live-p process)
                  124
                (process-exit-status process))
              (buffer-string))))))

(defun yeah-first--verify (root)
  "Run the live check of the model call in ROOT and report it.
Return the exit status of the check."
  (let* ((result (yeah-first--live-check root))
         (exit (car result))
         (output (cdr result)))
    (message "first through yeah: the live check of the model call exited %s"
             exit)
    (when (/= 0 exit)
      (message "first through yeah: the check printed:\n%s" output))
    exit))

(defun yeah-first--task ()
  "Run the task in this repository and return a failure message, or nil."
  (let* ((key (getenv "YEAH_TEST_KEY"))
         (host (or (getenv "YEAH_TEST_HOST") "api.minimax.io"))
         (endpoint (or (getenv "YEAH_TEST_ENDPOINT") "/v1/chat/completions"))
         (model (or (getenv "YEAH_TEST_MODEL") "MiniMax-M3"))
         (root (yeah-first--root))
         (target (expand-file-name "tests/live/live-model-call.el" root))
         (session-root (yeah-first--session-root root))
         (session nil)
         (control nil)
         (turn nil)
         (state nil)
         (failure nil))
    (unless key
      (message "first through yeah: skipped — no YEAH_TEST_KEY in the environment")
      (kill-emacs 0))
    (when (yeah-first--endpoint-read-p target)
      (message "first through yeah: the check already reads YEAH_TEST_ENDPOINT; verifying the standing state")
      (let ((exit (yeah-first--verify root)))
        (kill-emacs (if (= 0 exit) 0 1))))
    (setq gptel-backend
          (gptel-make-openai "yeah-first"
            :host host
            :endpoint endpoint
            :key key
            :models (list (intern model))))
    (setq gptel-model (intern model))
    (dolist (tool yeah-first--tools)
      (yeah-perm-rules-add (yeah-perm-rule-make tool "*" 'allow)))
    (setq session (yeah-session-open "first-through-yeah" session-root root))
    (setq control
          (yeah-control-new
           session
           (lambda (prompt callback)
             (yeah-gptel-request
              prompt
              callback
              :system (format "You are an agent inside Emacs, working in the repository of Yeah itself, at %s. You have tools: %s. Act with the tools; do not describe what you are about to do. Change no file outside the task. When the work is done and verified, call the finish tool with a summary."
                              root
                              (string-join yeah-first--tools ", "))))
           nil nil 3))
    (yeah-control-ask
     control
     (format
      "The live check tests/live/live-model-call.el of this repository hardcodes the endpoint of the provider: the call of `gptel-make-openai' in it passes :endpoint \"/v1/chat/completions\". Change that file so that the endpoint comes from the environment variable YEAH_TEST_ENDPOINT, with \"/v1/chat/completions\" as the default when the variable is not set, and name YEAH_TEST_ENDPOINT in the commentary list of the environment variables of the file. Then verify the change: from the root of this repository run %s -Q --batch -L lib -L . -L %s -l tests/live/live-model-call.el — the environment of the command already carries YEAH_TEST_KEY, YEAH_TEST_HOST, YEAH_TEST_ENDPOINT and YEAH_TEST_MODEL, and the check must answer with a shape that is not an error and exit 0; before the change it fails with HTTP 404, because the endpoint is wrong for this provider. Change no other file. When the change and the verification are done, call the finish tool with a summary of the change and the result of the verification."
      (shell-quote-argument (or (getenv "EMACS") "emacs"))
      (shell-quote-argument (file-name-directory (locate-library "gptel")))))
    (setq turn (yeah-control-active-turn control))
    (unless turn
      (message "first through yeah: the run did not start")
      (kill-emacs 1))
    (setq state (yeah-first--wait turn))
    (message "first through yeah: state=%S" state)
    (message "first through yeah: the journal of the session is %s"
             (plist-get session :path))
    (message "first through yeah: the journal holds %d records"
             (length (yeah-session-records session)))
    (unless (equal state 'completed)
      (setq failure (format "the run ended in %S" state)))
    (unless (yeah-first--endpoint-read-p target)
      (setq failure "the live check does not read YEAH_TEST_ENDPOINT after the run"))
    (let ((exit (yeah-first--verify root)))
      (unless (= 0 exit)
        (setq failure (format "the live check of the model call exited %s"
                              exit))))
    failure))

(let ((failure (yeah-first--task)))
  (when failure
    (message "first through yeah: %s" failure)
    (kill-emacs 1))
  (kill-emacs 0))

;;; live-first-through-yeah.el ends here
