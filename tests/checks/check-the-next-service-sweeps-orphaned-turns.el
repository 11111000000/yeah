;;; check-the-next-service-sweeps-orphaned-turns.el --- next start marks -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The journal of session-4-322527 holds a turn that started at
;; 2026-12-19T05:10:08 UTC and no word of death ever after: the service
;; that owned it died or hung mid-turn, and the runs of the journal
;; query answered "running (the turn is still open)" for it forever.
;; Nothing closes the turns of a dead service -- so the next service
;; does, once, on its start.
;;
;; The method is the one the production start uses: a child Emacs
;; serves ACP over a socket of a temporary data home, with the journals
;; of a dead turn, a healthy turn and a fresh open turn in the
;; sessions directory of its project.  The sweep runs before the
;; server binds the socket, so the existence of the socket is the word
;; that the sweep has run.  The check then reads:
;;
;; 1. the dead journal holds exactly one `turn-orphaned' record that
;;    names its turn_id and its reason;
;; 2. the healthy journal and the fresh journal are untouched;
;; 3. the runs of the journal query no longer answer "running" for the
;;    dead turn;
;; 4. a second service on the same fixture adds nothing -- the sweep
;;    is idempotent across restarts.
;;
;; Every wait is bounded.  No network is involved: the server serves a
;; file socket in the temporary directory and never sees a client.
;;
;; Exit codes: 0 -- the next service sweeps; 1 -- it does not; 2 --
;; the tree is not where we think.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-journal-query)
(require 'yeah-tools)
(require 'yeah-product)

(defconst yeah-check-sweep--idle 3600
  "The idle bound the child services use: the defcustom's default.")

(defun yeah-check-sweep--emacs ()
  "Return the Emacs program that runs the child service.
The server runs the same Emacs as this one: the running binary when
the platform can name it, so the check works where `emacs' is not on
PATH."
  (or (and (getenv "EMACS") (file-executable-p (getenv "EMACS")) (getenv "EMACS"))
      (executable-find "emacs")
      (and (file-executable-p "/proc/self/exe") "/proc/self/exe")
      (and (file-executable-p (expand-file-name "~/.nix-profile/bin/emacs"))
           (expand-file-name "~/.nix-profile/bin/emacs"))))

(defun yeah-check-sweep--lib-directory ()
  "Return the directory holding Yeah's Elisp modules."
  (file-name-directory (or (locate-library "yeah-acp") "yeah-acp.el")))

(defun yeah-check-sweep--now ()
  "Return the timestamp the journals of this check carry."
  (format-time-string "%Y-%m-%dT%H:%M:%S%z"))

(defun yeah-check-sweep--start-service (name socket fixture project)
  "Start the next service on SOCKET over the FIXTURE data home.
PROJECT is the default directory of the service; NAME distinguishes
the children of one check run.  Returns the child process.
The child inherits no YEAH_LIFE_SOCKET: the life of the session that
runs the check is not the life of the child, and a server that
watched the life of a foreign owner would die at once with \"the
owner of the server is gone\".  The unset is done by binding
`process-environment' around `make-process'; the child is a `exec'
of this process, so its environment is this process's environment
at spawn time.  (A null entry means \"unset\".)"
  (let ((process-environment
         (delete "YEAH_LIFE_SOCKET" process-environment)))
    (make-process
     :name name
     :buffer (generate-new-buffer (concat " *" name "*"))
     :command
     (list (yeah-check-sweep--emacs) "-Q" "--batch"
           "-L" (yeah-check-sweep--lib-directory)
           "--eval"
           (format "(progn (require 'yeah-acp) (setq yeah-data-home %S) \
(let ((default-directory %S)) (yeah-acp-serve-socket %S)))"
                   fixture project socket)))))

(defun yeah-check-sweep--wait-for-socket (socket child)
  "Wait, bounded, for the SOCKET of the CHILD service to appear.
The sweep of the start runs before the bind, so the socket is also
the word that the sweep has run.  Return non-nil while the child is
alive."
  (let ((deadline (+ (float-time) 20.0)))
    (while (and (not (file-exists-p socket))
                (process-live-p child)
                (< (float-time) deadline))
      (accept-process-output nil 0.1))
    (and (file-exists-p socket) (process-live-p child))))

(defun yeah-check-sweep--last-record (file)
  "Return the last parsed record of the journal FILE."
  (with-temp-buffer
    (insert-file-contents file)
    (goto-char (point-max))
    (forward-line -1)
    (json-parse-string
     (buffer-substring-no-properties (line-beginning-position)
                                     (line-end-position))
     :object-type 'plist)))

(defun yeah-check-sweep--line-count (file)
  "Return the number of records the journal FILE holds."
  (with-temp-buffer
    (insert-file-contents file)
    (count-lines (point-min) (point-max))))

(defun yeah-check-sweep--journal (dir session-id body)
  "Write a journal of SESSION-ID with BODY lines into the sessions DIR."
  (let* ((file (expand-file-name (concat session-id ".jsonl") dir))
         (now (yeah-check-sweep--now)))
    (with-temp-file file
      (insert "{\"type\":\"header\",\"schema_version\":1,\"id\":0,\"timestamp\":\""
              now "\",\"session_id\":\"" session-id
              "\",\"journal_path\":\"" file "\",\"cwd\":\"/tmp\"}\n")
      (dolist (line body) (insert line "\n")))
    file))

(condition-case err
    (let* ((fixture (make-temp-file "yeah-sweep-" t))
           (project (expand-file-name "project" fixture))
           (sessions (progn
                       (make-directory project t)
                       (let* ((yeah-data-home fixture)
                              (dir (expand-file-name
                                    "sessions"
                                    (yeah-product-session-root project))))
                         ;; The session root makes only projects/<hash>/.
                         (make-directory dir t)
                         dir)))
           (dead (yeah-check-sweep--journal
                  sessions "session-dead"
                  (list (concat "{\"type\":\"turn-start\",\"schema_version\":1,\"id\":1,\"timestamp\":\""
                                (yeah-check-sweep--now)
                                "\",\"turn_id\":\"dead-turn-1\",\"prompt\":\"the work that never finished\"}")
                        (concat "{\"type\":\"request-started\",\"schema_version\":1,\"id\":2,\"timestamp\":\""
                                (yeah-check-sweep--now)
                                "\",\"turn_id\":\"dead-turn-1\"}"))))
           (healthy (yeah-check-sweep--journal
                     sessions "session-healthy"
                     (list (concat "{\"type\":\"turn-start\",\"schema_version\":1,\"id\":1,\"timestamp\":\""
                                   (yeah-check-sweep--now)
                                   "\",\"turn_id\":\"ok-turn-1\",\"prompt\":\"the finished work\"}")
                           (concat "{\"type\":\"turn-end\",\"schema_version\":1,\"id\":2,\"timestamp\":\""
                                   (yeah-check-sweep--now)
                                   "\",\"turn_id\":\"ok-turn-1\",\"state\":\"completed\"}"))))
           (fresh (yeah-check-sweep--journal
                   sessions "session-fresh"
                   (list (concat "{\"type\":\"turn-start\",\"schema_version\":1,\"id\":1,\"timestamp\":\""
                                 (yeah-check-sweep--now)
                                 "\",\"turn_id\":\"fresh-turn-1\",\"prompt\":\"maybe still running\"}")
                         (concat "{\"type\":\"request-started\",\"schema_version\":1,\"id\":2,\"timestamp\":\""
                                 (yeah-check-sweep--now)
                                 "\",\"turn_id\":\"fresh-turn-1\"}"))))
           (zombie (yeah-check-sweep--journal
                    sessions "session-zombie"
                    (list (concat "{\"type\":\"kernel\",\"schema_version\":1,\"id\":1,\"timestamp\":\""
                                  (yeah-check-sweep--now)
                                  "\",\"digest\":\"deadbeef\",\"source\":\"/tmp\",\"version\":\"0.15.0\",\"commit\":\"0000000\",\"files\":89}"))))
           (complete (yeah-check-sweep--journal
                      sessions "session-complete"
                      (list (concat "{\"type\":\"turn-start\",\"schema_version\":1,\"id\":1,\"timestamp\":\""
                                    (yeah-check-sweep--now)
                                    "\",\"turn_id\":\"done-turn-1\",\"prompt\":\"the answered greeting\"}")
                            (concat "{\"type\":\"turn-end\",\"schema_version\":1,\"id\":2,\"timestamp\":\""
                                    (yeah-check-sweep--now)
                                    "\",\"turn_id\":\"done-turn-1\",\"state\":\"completed\"}")
                            (concat "{\"type\":\"usage-summary\",\"schema_version\":1,\"id\":3,\"timestamp\":\""
                                    (yeah-check-sweep--now)
                                    "\",\"turn_id\":\"done-turn-1\",\"input\":100,\"output\":10}"))))
           (sock1 (expand-file-name "serve-1.sock" fixture))
           (sock2 (expand-file-name "serve-2.sock" fixture))
           (failures nil))
      (unless (locate-library "yeah-acp")
        (kill-emacs 2))
      ;; The dead and the healthy journals are old; the fresh one was
      ;; written seconds ago.  The idle bound of the sweep is what
      ;; keeps the fresh one out of the word.
      (set-file-times dead (- (float-time) (+ yeah-check-sweep--idle 60)))
      (set-file-times healthy (- (float-time) (+ yeah-check-sweep--idle 60)))
      (set-file-times complete (- (float-time) (+ yeah-check-sweep--idle 60)))
      (set-file-times zombie (- (float-time) (+ yeah-check-sweep--idle 60)))
      ;; The first service sweeps on its start, before it binds the
      ;; socket.
      (let ((child (yeah-check-sweep--start-service
                    "yeah-sweep-child-1" sock1 fixture project)))
        (if (yeah-check-sweep--wait-for-socket sock1 child)
            (progn
              ;; 1. the dead journal carries the word of its turn.
              (let ((last (yeah-check-sweep--last-record dead)))
                (unless (equal (plist-get last :type) "turn-orphaned")
                  (push (format "the dead journal ends with %S, not turn-orphaned"
                                (plist-get last :type))
                        failures))
                (unless (equal (plist-get last :turn_id) "dead-turn-1")
                  (push (format "the turn-orphaned names %S, not the dead turn"
                                (plist-get last :turn_id))
                        failures))
                (unless (and (stringp (plist-get last :reason))
                             (string-match-p "orphaned" (plist-get last :reason)))
                  (push "the turn-orphaned carries no reason of the orphaning"
                        failures)))
              (unless (= (yeah-check-sweep--line-count dead) 4)
                (push (format "the dead journal holds %d records, not exactly one added"
                              (yeah-check-sweep--line-count dead))
                      failures))
              ;; 2. the healthy and the fresh journals are untouched.
              (unless (= (yeah-check-sweep--line-count healthy) 3)
                (push "the healthy journal was written to" failures))
              ;; 2b. a journal of a run that ended -- the last record is
              ;; usage-summary, which is not terminal, and no turn is
              ;; open -- must not gain an orphan it does not have.
              (unless (= (yeah-check-sweep--line-count complete) 4)
                (push (format "the complete journal holds %d records, not the 4 it was written with"
                              (yeah-check-sweep--line-count complete))
                      failures))
              (let ((last-complete (yeah-check-sweep--last-record complete)))
                (unless (equal (plist-get last-complete :type) "usage-summary")
                  (push (format "the complete journal ends with %S, not usage-summary"
                                (plist-get last-complete :type))
                        failures)))
              ;; 2c. a journal that was initialized and never used -- a
              ;; client opened a session and never sent a prompt -- is
              ;; closed by the sweep, not left as a zombie forever.
              (let ((last-zombie (yeah-check-sweep--last-record zombie)))
                (unless (equal (plist-get last-zombie :type) "session-orphaned")
                  (push (format "the zombie journal ends with %S, not session-orphaned"
                                (plist-get last-zombie :type))
                        failures))
                (unless (and (stringp (plist-get last-zombie :reason))
                             (string-match-p "never" (plist-get last-zombie :reason)))
                  (push "the session-orphaned carries no reason of the session that was never used"
                        failures)))
              (unless (= (yeah-check-sweep--line-count zombie) 3)
                (push (format "the zombie journal holds %d records, not exactly one added"
                              (yeah-check-sweep--line-count zombie))
                      failures))
              (unless (= (yeah-check-sweep--line-count fresh) 3)
                (push "the fresh journal was written to before its idle bound"
                      failures))
              ;; 3. the runs of the journal query no longer say running.
              (let* ((spec (car (yeah-journal-query-tools)))
                     (runs (yeah-tools--validate-and-apply
                            "journal-query" spec (list dead nil "runs")))
                     (entries (plist-get (plist-get runs :metadata) :entries))
                     (terminal (and entries (plist-get (nth 0 entries)
                                                       :terminal))))
                (unless (= (length entries) 1)
                  (push (format "the runs of the dead journal answer %d turns"
                                (length entries))
                        failures))
                (when (stringp terminal)
                  (when (string-match-p "running" terminal)
                    (push (format "the dead turn still reads as %S" terminal)
                          failures))
                  (unless (string-match-p "orphaned" terminal)
                    (push (format "the dead turn reads %S, not the orphaning"
                                  terminal)
                          failures))))
              ;; The word of the first service is done; it may end.
              (delete-process child))
          (push (format "the first service never bound its socket; it said: %S"
                        (and (process-buffer child)
                             (with-current-buffer (process-buffer child)
                               (buffer-string))))
                failures)
          (when (process-live-p child)
            (delete-process child))))
      ;; 4. A second service on the same fixture adds nothing.
      (let ((before (list (yeah-check-sweep--line-count dead)
                          (yeah-check-sweep--line-count healthy)
                          (yeah-check-sweep--line-count complete)
                          (yeah-check-sweep--line-count zombie)
                          (yeah-check-sweep--line-count fresh)))
            (child (yeah-check-sweep--start-service
                    "yeah-sweep-child-2" sock2 fixture project)))
        (if (yeah-check-sweep--wait-for-socket sock2 child)
            (progn
              (let ((after (list (yeah-check-sweep--line-count dead)
                                 (yeah-check-sweep--line-count healthy)
                                 (yeah-check-sweep--line-count complete)
                                 (yeah-check-sweep--line-count zombie)
                                 (yeah-check-sweep--line-count fresh))))
                (unless (equal before after)
                  (push (format "a second start wrote again: %S became %S"
                                before after)
                        failures)))
              (delete-process child))
          (push (format "the second service never bound its socket; it said: %S"
                        (and (process-buffer child)
                             (with-current-buffer (process-buffer child)
                               (buffer-string))))
                failures)
          (when (process-live-p child)
            (delete-process child))))
      ;; The verdict.
      (dolist (failure failures)
        (message "FAIL: %s" failure))
      (delete-directory fixture t)
      (kill-emacs (if failures 1 0)))
  (error
   (message "check-the-next-service-sweeps-orphaned-turns: %S" err)
   (kill-emacs 1)))

;;; check-the-next-service-sweeps-orphaned-turns.el ends here
