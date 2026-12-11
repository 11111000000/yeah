;;; check-the-wire-carries-the-road-to-the-answer.el --- the reasoning reaches the client whole -*- lexical-binding: t; coding: utf-8; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The observation of the owner of 2026-12-08: the panel of Thinking of
;; a live session showed "waiting for the provider" and not the words of
;; the reasoning, and the journal held excerpts of the road cut at two
;; thousand characters with a marker of the part that was lost.
;;
;; Since wave i51 the marker of the wait yields to the first thought: a
;; request that answers within `yeah-acp-wait-marker-delay' (half a
;; second in this check) never names the provider as waited for, and a
;; request that stays silent past the delay names it then.  The road is
;; checked against a real server on its standard output, in both shapes:
;;
;; 1. A model that answers at once: the reasoning travels whole -- a
;;    road of more than three thousand characters reaches the client
;;    with its end and without a marker of a cut -- and no thought of
;;    "waiting for the provider" rides in front of it.
;; 2. A model that stays silent for a second: the thought of the wait
;;    travels first, and the reasoning follows it.
;;
;; The model is a fake that answers with a long reasoning and then the
;; `finish' tool; no network is touched.
;;
;; Exit codes: 0 -- the marker yields and the road travels whole;
;; 1 -- one of them does not.

;;; Code:

(require 'cl-lib)
(require 'json)

(defvar yeah-check--failures nil
  "The failures this check found.")

(defvar yeah-check--chunks nil
  "The raw chunks the server wrote to its standard output.")

(defun yeah-check--emacs ()
  "Return the Emacs program to run the server."
  (or (and (getenv "EMACS") (file-executable-p (getenv "EMACS")) (getenv "EMACS"))
      (executable-find "emacs")
      (and (file-executable-p "/proc/self/exe") "/proc/self/exe")
      (and (file-executable-p (expand-file-name "~/.nix-profile/bin/emacs"))
           (expand-file-name "~/.nix-profile/bin/emacs"))))

(defun yeah-check--lib-directory ()
  "Return the directory holding Yeah's Elisp modules."
  (file-name-directory (or (locate-library "yeah-acp") "yeah-acp.el")))

(defun yeah-check--child-command (data-home silent-seconds)
  "Return the argv of the server process.
DATA-HOME is the data home of the server.  The model of the check is a
transport that stays silent for SILENT-SECONDS and then answers with a
long reasoning and the finish tool; the delay of the wait marker is half
a second, so a silent second is past it and an instant answer is not."
  (list (yeah-check--emacs) "-Q" "--batch"
        "-L" (yeah-check--lib-directory)
        "-l" "yeah-acp"
        "--eval"
        (format
         (concat "(progn (setq yeah-data-home %S) "
                 "(setq yeah-acp-wait-marker-delay 0.5) "
                 "(defun yeah-check--transport (prompt callback) "
                 "(sleep-for %s) "
                 "(funcall callback "
                 "(cons 'reasoning "
                 "(concat \"THE-ROAD \" (make-string 3000 ?.) "
                 "\" THE-END-OF-THE-ROAD\"))) "
                 "(funcall callback (list 'tool-call "
                 "(list (list :name \"finish\") "
                 "(list \"the road is done\") "
                 ;; The finish carries no continuation of its own: the
                 ;; delivery guard of the run refuses a finish without
                 ;; words, and a call with no continuation is answered
                 ;; by the run itself -- the fake model of the check
                 ;; has no provider to continue for it.
                 "nil)))) "
                 "(yeah-acp-serve #'yeah-check--transport))")
         data-home silent-seconds)))

(defun yeah-check--start (command)
  "Start the server process with COMMAND and return it."
  (setq yeah-check--chunks nil)
  (make-process :name "yeah-wire-road"
                :buffer nil
                :command command
                :coding 'binary
                :filter (lambda (_process chunk)
                          (push chunk yeah-check--chunks))))

(defun yeah-check--all-lines ()
  "Return the complete lines the server wrote so far."
  (let ((raw (apply #'concat (reverse yeah-check--chunks))))
    (if (string-empty-p raw)
        nil
      (let ((pieces (split-string raw "\n" nil)))
        (mapcar (lambda (line) (decode-coding-string line 'utf-8))
                (butlast pieces 1))))))

(defun yeah-check--thoughts ()
  "Return the texts of the thought chunks in the order they arrived."
  (let (texts)
    (dolist (line (yeah-check--all-lines))
      (let ((message (condition-case nil
                        (json-parse-string line :object-type 'plist
                                           :array-type 'list)
                      (error nil))))
        (when (and message (equal "session/update" (plist-get message :method)))
          (let* ((params (plist-get message :params))
                 (update (plist-get params :update))
                 (content (plist-get update :content)))
            (when (equal "agent_thought_chunk"
                         (plist-get update :sessionUpdate))
              (when (listp content)
                (push (plist-get content :text) texts)))))))
    (nreverse texts)))

(defun yeah-check--await (predicate &optional timeout)
  "Pump the event loop until PREDICATE returns non-nil, at most TIMEOUT seconds."
  (let ((deadline (+ (float-time) (or timeout 20))))
    (while (and (< (float-time) deadline)
                (not (funcall predicate)))
      (accept-process-output nil 0.05))
    (funcall predicate)))

(defun yeah-check--send (process object)
  "Send OBJECT as one JSON line to PROCESS."
  (process-send-string process (concat (json-serialize object) "\n")))

(defun yeah-check--await-response (process id &optional timeout)
  "Wait for the response with ID from PROCESS and return its result."
  (let ((result nil)
        (found nil))
    (yeah-check--await
     (lambda ()
       (dolist (line (yeah-check--all-lines))
         (let ((message (condition-case nil
                           (json-parse-string line :object-type 'plist
                                              :array-type 'list)
                         (error nil))))
           (when (and message (equal id (plist-get message :id)))
             (setq result (plist-get message :result)
                   found t))))
       found)
     timeout)
    result))

(defun yeah-check--run-one (silent-seconds)
  "Run one server whose model waits SILENT-SECONDS and return its thoughts."
  (let* ((data-home (make-temp-file "yeah-wire-road" t))
         (process nil)
         (thoughts nil))
    (unwind-protect
        (progn
          (setq process (yeah-check--start
                         (yeah-check--child-command data-home silent-seconds)))
          ;; the handshake
          (yeah-check--send
           process
           (list :jsonrpc "2.0" :id 1 :method "initialize"
                 :params (list :protocolVersion 1 :clientCapabilities (list))))
          (unless (yeah-check--await-response process 1 20)
            (push "the handshake was not answered" yeah-check--failures))
          ;; a session
          (yeah-check--send
           process
           (list :jsonrpc "2.0" :id 2 :method "session/new"
                 :params (list :cwd data-home :mcpServers nil)))
          (let* ((session (yeah-check--await-response process 2 20))
                 (session-id (plist-get session :sessionId)))
            (unless session-id
              (push "the session was not created" yeah-check--failures))
            (when session-id
              ;; a prompt: the fake model waits, thinks and then finishes
              (yeah-check--send
               process
               (list :jsonrpc "2.0" :id 3 :method "session/prompt"
                     :params (list :sessionId session-id
                                   :prompt (vector (list :type "text"
                                                         :text "think")))))
              (unless (yeah-check--await-response process 3 30)
                (push "the prompt was not answered" yeah-check--failures))))
          ;; Dwell past the delay of the marker: a marker that should not
          ;; travel has the time to arrive and be caught, so a control
          ;; that stops the cancellation is caught here and not by luck
          ;; of the timing of the reading.
          (let ((start (float-time)))
            (yeah-check--await
             (lambda () (>= (- (float-time) start) 0.8))))
          (setq thoughts (yeah-check--thoughts)))
      (when (process-live-p process)
        (ignore-errors (process-send-eof process)))
      (ignore-errors (delete-directory data-home t)))
    thoughts))

(defun yeah-check--wait-position (thoughts)
  "Return the position of the thought of the wait in THOUGHTS, or nil."
  (cl-position-if
   (lambda (text)
     (and (stringp text)
          (string-match-p "waiting for the provider" text)))
   thoughts))

(defun yeah-check--road-position (thoughts)
  "Return the position of the reasoning road in THOUGHTS, or nil."
  (cl-position-if
   (lambda (text)
     (and (stringp text)
          (string-match-p "THE-END-OF-THE-ROAD" text)))
   thoughts))

(let ((instant (yeah-check--run-one 0))
      (silent (yeah-check--run-one 1)))
  ;; A model that answers at once: the marker yields, the road is whole.
  (let* ((wait-position (yeah-check--wait-position instant))
         (road-position (yeah-check--road-position instant))
         (road (and road-position (nth road-position instant))))
    (when wait-position
      (push "a request that answers within the delay still says the provider was waited for"
            yeah-check--failures))
    (unless road-position
      (push "the reasoning did not reach the client as a thought"
            yeah-check--failures))
    (when (and road (stringp road))
      (when (string-match-p "characters more" road)
        (push "the reasoning reached the client cut, with a marker of the part that was lost"
              yeah-check--failures))
      (unless (string-match-p "THE-ROAD" road)
        (push "the reasoning on the wire does not carry the head of the road"
              yeah-check--failures))))
  ;; A model that stays silent: the wait is named, the road follows it.
  (let* ((wait-position (yeah-check--wait-position silent))
         (road-position (yeah-check--road-position silent)))
    (unless wait-position
      (push "the wait of the provider is not named on the wire of a request that stayed silent"
            yeah-check--failures))
    (unless road-position
      (push "the reasoning of the silent request did not reach the client as a thought"
            yeah-check--failures))
    (when (and wait-position road-position)
      (unless (< wait-position road-position)
        (push "the reasoning does not follow the wait that names it"
              yeah-check--failures))))
  (dolist (failure yeah-check--failures)
    (message "wire-road: %s" failure))
  (if yeah-check--failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-wire-carries-the-road-to-the-answer.el ends here
