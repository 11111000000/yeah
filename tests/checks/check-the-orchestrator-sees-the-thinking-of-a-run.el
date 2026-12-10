;;; check-the-orchestrator-sees-the-thinking-of-a-run.el --- the orchestrator sees the thinking -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The gap: the reasoning of the model travels as thought chunks, but the
;; state of the run does not travel at all.  A client that renders the run
;; by its last tool call shows a read that ended minutes ago while the
;; model thinks, because between the tool that ended and the thought that
;; follows the wire says nothing: the live session of 2026-12-10
;; (session-3-9c44f5, the turn of 13:37) thought in phases of two and
;; three minutes, and the person watched a reading that was over.
;;
;; This check starts a real ACP service on a socket and proves four things
;; on the wire:
;;
;; 1. the client that asked for the thinking receives it: a request that
;;    began says `thinking', and the tool that was called and the finish
;;    that ended the run say `ended';
;; 2. every `thinking' is ended before the next one begins: the state
;;    alternates, and the last state of the run is `ended';
;; 3. the notification names the session it belongs to;
;; 4. the client that asked for nothing receives nothing: the vocabulary
;;    of Yeah travels only where it was asked for.
;;
;; The model here is a FAKE (the model is a FAKE): it asks for the `read'
;; tool and then ends the run with the `finish' tool, so the run holds two
;; requests, one tool call and one finish -- the exact shape the state of
;; the thinking has to survive.
;;
;; Exit codes: 0 -- the orchestrator saw the thinking of the run; 1 -- it
;; did not.

;;; Code:

(require 'cl-lib)
(require 'yeah-acp-vocabulary)
(require 'yeah-service)

(load (expand-file-name "tests/support/yeah-acp-client.el") nil t)

(defvar yeah-check--failures nil
  "The failures this check found.")

(defun yeah-check--model-source ()
  "Return the source of the fake model of the check.
The model is a file of its own and not a string in a check: the service loads
it in its own Emacs, and a source that is written twice is a source that is
written twice."
  (with-temp-buffer
    (insert-file-contents (expand-file-name "tests/support/yeah-tool-call-model.el"))
    (buffer-string)))

(defun yeah-check--start (name data-home)
  "Start the service of the check under NAME with the data home DATA-HOME.
The model of the service is the fake one of the checks."
  (yeah-service-start name
                      (yeah-check--model-source)
                      data-home
                      "#'yeah-tool-call-model-transport"
                      t
                      nil))

(defun yeah-check--thinking (updates)
  "Return the parameters of the notifications of the thinking UPDATES carry.
The thinking of a run travels as a notification of a method of Yeah that is
not a method of ACP: the client of the orchestrator learns it through the
plugin that turns it into the row of the timeline."
  (delq nil
        (mapcar (lambda (message)
                  (when (equal yeah-acp-thinking-method (plist-get message :method))
                    (plist-get message :params)))
                updates)))

(defun yeah-check--states (thinking)
  "Return the states of the THINKING notifications in their order."
  (mapcar (lambda (params) (plist-get params :state)) thinking))

(defun yeah-check--alternates-p (states)
  "Return non-nil when STATES never repeat `thinking' and end with `ended'.
Every `thinking' must be answered by an `ended' before the next one begins.
The `ended' may repeat: the tool, the finish and the end of the run all say
it, and saying it twice is not a lie.  A run that never says it again is: a
state that stays `thinking' after the run is over is drawn as a lie."
  (and (not (member '("thinking" "thinking")
                    (seq-mapn #'list states (cdr states))))
       (equal "ended" (car (last states)))))

(defun yeah-check--drive (client workspace)
  "Open a session on CLIENT in WORKSPACE, run a prompt, and return its id.
The workspace holds the file the fake model reads, so the run holds a tool
call between its two requests."
  (let* ((answer (yeah-acp-client-request client "session/new"
                                             (list :cwd workspace)))
         (session-id (plist-get (plist-get answer :result) :sessionId)))
    (unless session-id
      (push "the session was not opened" yeah-check--failures))
    (when session-id
      (yeah-acp-client-request client "session/prompt"
                                (list :sessionId session-id
                                      :prompt (vector (list :type "text"
                                                             :text "read the marker")))
                                60))
    session-id))

(let* ((data-home (make-temp-file "yeah-thinking" t))
       (workspace (make-temp-file "yeah-thinking-work" t))
       (name (format "yeah-thinking-%d" (random 1000000)))
       (client nil)
       (updates nil)
       (plain nil)
       (plain-updates nil))
  (unwind-protect
      (progn
        (with-temp-file (expand-file-name "marker.txt" workspace)
          (insert "the marker of the session"))
        (yeah-check--start name data-home)
        ;; The client that asked for the thinking of a run.
        (let ((connection (yeah-acp-client-connect (yeah-service-socket-path name))))
          (setq client (nth 0 connection)
                updates (nth 2 connection)))
        (let ((answer (yeah-acp-client-request
                       client "initialize"
                       (list :protocolVersion 1
                             :clientCapabilities
                             (list :_meta (list yeah-acp-thinking-capability t))))))
          (unless (plist-get answer :result)
            (push "the handshake was not answered" yeah-check--failures)))
        (let ((session-id (yeah-check--drive client workspace)))
          (let* ((thinking (yeah-check--thinking (funcall updates)))
                 (states (yeah-check--states thinking)))
            ;; 1: the thinking reached the client that asked for it.
            (unless (member "thinking" states)
              (push "the wire carried no thinking of a run: the client that renders the run by its last tool call had nothing to draw"
                    yeah-check--failures))
            (unless (member "ended" states)
              (push "the wire never said the thinking ended: a run that finished left its thinking behind"
                    yeah-check--failures))
            ;; 2: the state alternates and ends with `ended'.
            (unless (yeah-check--alternates-p states)
              (push (format "the thinking did not alternate to its end: %S" states)
                    yeah-check--failures))
            ;; 3: the thinking names the session it belongs to.
            (unless (member session-id
                            (mapcar (lambda (params)
                                      (plist-get params :sessionId))
                                    thinking))
              (push (format "the thinking did not name its session: %S does not hold %s"
                            (mapcar (lambda (params)
                                      (plist-get params :sessionId))
                                    thinking)
                            session-id)
                    yeah-check--failures))))
        ;; 4: the client that asked for nothing gets nothing.
        (let ((connection (yeah-acp-client-connect (yeah-service-socket-path name))))
          (setq plain (nth 0 connection)
                plain-updates (nth 2 connection)))
        (yeah-acp-client-request plain "initialize" (list :protocolVersion 1))
        (yeah-check--drive plain workspace)
        (let ((thinking (yeah-check--thinking (funcall plain-updates))))
          (unless (null thinking)
            (push (format "the plain client received the thinking of a run: it did not ask for it: %S"
                          thinking)
                  yeah-check--failures))))
    (when client (ignore-errors (yeah-client-close client)))
    (when plain (ignore-errors (yeah-client-close plain)))
    (ignore-errors (yeah-service-stop name))
    (ignore-errors (delete-directory data-home t))
    (ignore-errors (delete-directory workspace t)))
  (dolist (failure yeah-check--failures)
    (message "thinking: %s" failure))
  (if yeah-check--failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-orchestrator-sees-the-thinking-of-a-run.el ends here.
