;;; check-replay-carries-the-streamed-answer.el --- a restart shows the answer the live wire showed -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The live turn of 2026-12-08 14:19 wrote its whole self-portrait
;; beside the call of `finish', and the restart of the agent in Paseo
;; lost the answer and kept the verdict: the words traveled the stream
;; to the client, but the journal held no record of them, and the
;; replay of the journal is all a restarted client gets.
;;
;; The replay now carries what the live wire showed.  This check runs
;; the whole road: a service answers a prompt whose answer is words and
;; a call of `finish'; the service dies; a second service opens the
;; session again and replays its journal; and the client of the second
;; service receives the answer, the verdict, and no stub of a request
;; that was never part of the transcript.
;;
;; Three things are checked here.
;;
;; 1. The live client sees the words and the verdict as they happen.
;; 2. The replayed client sees the words and the verdict again.
;; 3. The replay carries no "waiting for the provider" stub.
;;
;; The model here is a FAKE (tests/support/yeah-stream-model.el): an
;; answer of words beside the call of `finish'.  No network is touched.
;;
;; Exit codes: 0 -- the restart shows the answer; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-client)
(require 'yeah-service)

(load (expand-file-name "tests/support/yeah-acp-client.el") nil t)

(load (expand-file-name "tests/support/yeah-stream-model.el") nil t)

(defconst yeah-check--answer
  "The answer the stream carried to the client."
  "The words the model wrote before it asked for `finish'.")

(defvar yeah-check--failures nil
  "The failures this check found.")

(defun yeah-check--start (name data-home)
  "Start a service under NAME with the data home DATA-HOME.
The model of the service is the fake one of this check."
  (let ((source
         (with-temp-buffer
           (insert-file-contents
            (expand-file-name "tests/support/yeah-stream-model.el"))
           (buffer-string))))
    (yeah-service-start name source data-home
                        "#'yeah-stream-model--transport" t nil)))

(defun yeah-check--chunks (updates)
  "Return the payloads of the agent message chunks of UPDATES."
  (let* ((list (if (functionp updates) (funcall updates) updates))
         (chunks nil))
    (dolist (update list)
      (let ((inner (plist-get update :params)))
        (when inner (setq inner (plist-get inner :update)))
        (when (and inner
                   (equal "agent_message_chunk"
                          (plist-get inner :sessionUpdate)))
          (let ((content (plist-get inner :content)))
            (when content (push (plist-get content :text) chunks))))))
    (nreverse chunks)))

(let* ((home (make-temp-file "yeah-replay" t))
       (data-home (expand-file-name "data" home))
       (workspace (expand-file-name "work" home)))
  (make-directory workspace t)
  (let (client-1 updates-1 session-id answer live-chunks
        client-2 updates-2 replay-chunks)
    (unwind-protect
        (progn
        ;; the first service: the prompt runs, the words and the verdict
        ;; travel to the client as they happen
        (yeah-check--start "yeah-replay-1" data-home)
        (let ((connection (yeah-acp-client-connect
                           (yeah-service-socket-path "yeah-replay-1"))))
          (setq client-1 (nth 0 connection)
                updates-1 (nth 2 connection)))
        (yeah-acp-client-request client-1 "initialize"
                                 (list :protocolVersion 1))
        (let ((answer (yeah-acp-client-request
                       client-1 "session/new"
                       (list :cwd workspace :mcpServers nil))))
          (setq session-id (plist-get (plist-get answer :result) :sessionId))
          (unless (stringp session-id)
            (push "the first service did not answer a session id"
                  yeah-check--failures)))
        (when session-id
          (setq answer (yeah-acp-client-request
                        client-1 "session/prompt"
                        (list :sessionId session-id
                              :prompt (vector (list :type "text"
                                                    :text "know thyself")))))
          (unless (equal "end_turn"
                         (plist-get (plist-get answer :result) :stopReason))
            (push (format "the run of the first service did not end_turn: %S"
                          answer)
                  yeah-check--failures)))
        (setq live-chunks (yeah-check--chunks updates-1))
        (unless (member yeah-check--answer live-chunks)
          (push (format "the live client did not see the answer: %S" live-chunks)
                yeah-check--failures))
        (unless (member "the verdict of the run" live-chunks)
          (push (format "the live client did not see the verdict: %S" live-chunks)
                yeah-check--failures))
        (ignore-errors (yeah-client-close client-1))
        (ignore-errors (yeah-service-stop "yeah-replay-1"))
        (setq client-1 nil)
        ;; the second service: the session opens again, and the replay
        ;; rebuilds what the first client saw
        (yeah-check--start "yeah-replay-2" data-home)
        (let ((connection (yeah-acp-client-connect
                           (yeah-service-socket-path "yeah-replay-2"))))
          (setq client-2 (nth 0 connection)
                updates-2 (nth 2 connection)))
        (yeah-acp-client-request client-2 "initialize"
                                 (list :protocolVersion 1))
        (let ((answer (yeah-acp-client-request
                       client-2 "session/load"
                       (list :sessionId session-id
                             :cwd workspace
                             :mcpServers nil))))
          (unless (plist-get answer :result)
            (push (format "the second service did not load the session: %S"
                            answer)
                  yeah-check--failures)))
        (setq replay-chunks (yeah-check--chunks updates-2))
        (unless (member yeah-check--answer replay-chunks)
          (push (format "the replay did not carry the answer: %S" replay-chunks)
                yeah-check--failures))
        (unless (member "the verdict of the run" replay-chunks)
          (push (format "the replay did not carry the verdict: %S" replay-chunks)
                yeah-check--failures))
        (dolist (chunk replay-chunks)
          (when (equal chunk "waiting for the provider")
            (push "the replay carried the stub of a request that was never
part of the transcript"
                  yeah-check--failures))))
      ;; the cleanup: both clients closed, both services stopped, the
      ;; temporary home of the check deleted
      (when client-1 (ignore-errors (yeah-client-close client-1)))
      (when client-2 (ignore-errors (yeah-client-close client-2)))
      (ignore-errors (yeah-service-stop "yeah-replay-1"))
      (ignore-errors (yeah-service-stop "yeah-replay-2"))
      (ignore-errors (delete-directory home t))))
  (dolist (failure yeah-check--failures)
    (message "replay-answer: %s" failure))
  (if yeah-check--failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-replay-carries-the-streamed-answer.el ends here
