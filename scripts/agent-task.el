;;; agent-task.el --- hand a task to the live agent over the wire -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The road of the fixed point: a task from the plan is given to the
;; agent itself, this driver holds the connection while the chain of
;; micro-runs settles (a client that walks away cancels the next
;; micro-run), and the run prints the metrics the quality measurement
;; reads: the session, the updates, the tool calls, the permissions
;; and the wall clock.  The summary names the session; the journal of
;; the session is the witness of what happened.
;;
;; Usage:
;;   emacs -Q --batch -l scripts/agent-task.el -- \
;;       --socket /tmp/yeah-1001/yeah-service-paseo.sock \
;;       --cwd /home/az/Projects/yeah --task-file task.txt [--timeout 1500]
;;
;; The task text comes from --task-file or --task.  Exit codes: 0 — the
;; turn answered; 2 — the wire or the arguments failed; 3 — the timeout
;; cancelled the run (unknown is never pass).
;;
;; The driver was a python program until the wave of 2026-12-17: the
;; tree whose kernel is Emacs no longer keeps a second runtime for the
;; road of the fixed point.  The wire is line-delimited JSON, Emacs
;; reads and writes it natively, and the waiting rides the event loop
;; of the process, not a sleep.

;;; Code:

(require 'cl-lib)
(require 'json)

(defvar agent-task--proc nil)
(defvar agent-task--results nil)
(defvar agent-task--parsed 1)
(defvar agent-task--done nil)
(defvar agent-task--updates nil)
(defvar agent-task--perm-count 0)

(defun agent-task--reset ()
  "Return every counter of the driver to its opening state."
  (setq agent-task--results (make-hash-table :test #'equal)
        agent-task--parsed 1
        agent-task--done nil
        agent-task--updates nil
        agent-task--perm-count 0))

(defun agent-task--send (obj)
  "Send the JSON object OBJ to the service as one line."
  (when (process-live-p agent-task--proc)
    (process-send-string agent-task--proc
                         (concat (json-serialize obj) "\n"))))

(defun agent-task--handle-line (proc line)
  "Handle one LINE of the wire that arrived from PROC."
  (let ((msg (condition-case nil
                (json-parse-string line
                                   :object-type 'plist
                                   :array-type 'list
                                   :null-object nil
                                   :false-object :false)
              (error nil))))
    (cond
     ((null msg)
      (princ (format "BADLINE %s\n"
                     (substring line 0 (min 160 (length line))))))
     ((and (plist-get msg :id)
           (or (plist-member msg :result)
               (plist-member msg :error)))
      (puthash (plist-get msg :id) msg agent-task--results)
      (when (equal (plist-get msg :id) 3)
        (setq agent-task--done t)))
     (t
      (let ((method (plist-get msg :method)))
        (cond
         ((equal method "session/update")
          (let* ((update (plist-get (plist-get msg :params) :update))
                 (kind (plist-get update :sessionUpdate)))
            (push kind agent-task--updates)
            (cond
             ((equal kind "agent_message_chunk")
              (let* ((text (or (plist-get
                                (plist-get update :content) :text)
                               ""))
                     (short (substring text 0 (min 400 (length text)))))
                ;; The newlines of the answer travel as they are: a
                ;; multi-line composition that arrives flattened into
                ;; " | " reads as a broken table, and the fixed-point
                ;; run of 2026-12-17 (session-1-50a6e0) looked exactly
                ;; like that in the driver's own output while its
                ;; journal held a clean multi-line answer.
                (princ (format "MSG %s\n" short))))
             ((equal kind "tool_call")
              (princ (format "TOOL %s\n" (or (plist-get update :title) "")))))))
         ((equal method "session/request_permission")
          (cl-incf agent-task--perm-count)
          (let* ((options (or (plist-get (plist-get msg :params) :options)
                              nil))
                 (pick (if options
                           (plist-get (car options) :optionId)
                         "proceed_once")))
            (agent-task--send
             (list :jsonrpc "2.0" :id (plist-get msg :id)
                   :result (list :outcome (list :outcome "selected"
                                                :optionId pick))))
            (princ "PERM allowed\n")))))))))

(defun agent-task--filter (proc string)
  "Read the STRING that arrived from PROC, one line at a time."
  (with-current-buffer (process-buffer proc)
    (goto-char (point-max))
    (insert string)
    (catch 'incomplete
      (while t
        (let ((nl (save-excursion
                    (goto-char agent-task--parsed)
                    (search-forward "\n" nil t))))
          (unless nl
            (throw 'incomplete nil))
          (let ((line (buffer-substring-no-properties
                       agent-task--parsed (1- nl))))
            (setq agent-task--parsed nl)
            (when (> (length line) 0)
              (agent-task--handle-line proc line))))))))

(defun agent-task--rpc (id obj &optional timeout)
  "Send OBJ with the id ID and wait for its answer, TIMEOUT seconds."
  (agent-task--send obj)
  (let ((deadline (+ (float-time) (or timeout 30))))
    (while (and (not (gethash id agent-task--results))
                (< (float-time) deadline)
                (process-live-p agent-task--proc))
      (accept-process-output agent-task--proc 0.2))
    (gethash id agent-task--results)))

(defun agent-task--parse-args (args)
  "Return the options of the driver as a plist of ARGS."
  (let ((socket nil)
        (cwd ".")
        (task-file nil)
        (task-text nil)
        (timeout 1500)
        (client-id nil))
    (while args
      (pcase (pop args)
        ("--socket" (setq socket (pop args)))
        ("--cwd" (setq cwd (pop args)))
        ("--task-file" (setq task-file (pop args)))
        ("--task" (setq task-text (pop args)))
        ("--timeout" (setq timeout (string-to-number (pop args))))
        ("--client-id" (setq client-id (pop args)))
        (_ nil)))
    (list :socket socket :cwd cwd :task-file task-file
          :task task-text :timeout timeout :client-id client-id)))

(defun agent-task--connect (socket)
  "Connect to the service socket SOCKET; return the process, or nil."
  (condition-case err
      (make-network-process
       :name "agent-task"
       :buffer (generate-new-buffer " *agent-task-wire*")
       :family 'local
       :service socket
       :filter #'agent-task--filter)
    (error
     (princ (format "agent-task: the socket is not listening: %s\n"
                    (error-message-string err)))
     nil)))

(defun agent-task--initialize ()
  "Initialize the wire; return the result of the handshake, or nil."
  (let* ((msg (agent-task--rpc
               1
               (list :jsonrpc "2.0" :id 1 :method "initialize"
                     :params (list :protocolVersion 1))
               20))
         (result (and msg (plist-get msg :result))))
    (unless result
      (princ "agent-task: the wire did not answer rpc 1\n"))
    result))

(defun agent-task--open-session (cwd client-id)
  "Open a session in CWD for CLIENT-ID; return the session id, or nil."
  (let* ((msg (agent-task--rpc
               2
               (append (list :jsonrpc "2.0" :id 2 :method "session/new"
                             :params (list :cwd cwd))
                       (when client-id
                         (list :_meta (list :agentId client-id))))
               20))
         (session-id (and msg
                          (plist-get (plist-get msg :result) :sessionId))))
    (unless session-id
      (princ "agent-task: the session did not open\n"))
    session-id))

(defun agent-task--prompt (session-id task)
  "Send the TASK to the session SESSION-ID."
  (agent-task--send
   (list :jsonrpc "2.0" :id 3 :method "session/prompt"
         :params (list :sessionId session-id
                       :prompt (vector (list :type "text" :text task))))))

(defun agent-task--wait (timeout)
  "Wait for the answer of the prompt, TIMEOUT seconds; return done."
  (let ((deadline (+ (float-time) timeout)))
    (while (and (not agent-task--done)
                (< (float-time) deadline)
                (process-live-p agent-task--proc))
      (accept-process-output nil 1))
    agent-task--done))

(defun agent-task--summary (session-id task start)
  "Print the summary of the run of SESSION-ID that began at START."
  (let ((kinds (sort (delete-dups
                      (delq nil (copy-sequence agent-task--updates)))
                     #'string<)))
    (princ (format
            "SUMMARY session=%s updates=%d kinds=%s perms=%d wall=%.0fs task=%d chars\n"
            session-id (length agent-task--updates)
            (if kinds
                (format "[%s]" (mapconcat #'identity kinds ","))
              "[]")
            agent-task--perm-count
            (- (float-time) start)
            (length task)))))

(defun agent-task--main ()
  "Drive one task to the live agent; return the exit code."
  (agent-task--reset)
  (let* ((opts (agent-task--parse-args command-line-args-left))
         (socket (plist-get opts :socket))
         (cwd (plist-get opts :cwd))
         (task (or (and (plist-get opts :task-file)
                        (with-temp-buffer
                          (insert-file-contents (plist-get opts :task-file))
                          (buffer-string)))
                   (plist-get opts :task)))
         (timeout (plist-get opts :timeout))
         (client-id (plist-get opts :client-id))
         (start (float-time)))
    (cond
     ((not (and socket (> (length socket) 0)))
      (princ "agent-task: no socket given (--socket)\n")
      2)
     ((not (and task (> (length task) 0)))
      (princ "agent-task: no task given (--task-file or --task)\n")
      2)
     (t
      (setq agent-task--proc (agent-task--connect socket))
      (if (null agent-task--proc)
          2
        (let ((init (agent-task--initialize)))
          (if (null init)
              2
            (let ((agent-info (plist-get init :agentInfo)))
              (princ (format "INIT agent=%s\n"
                             (if agent-info
                                 (json-serialize agent-info)
                               "null"))))
            (let ((session-id (agent-task--open-session cwd client-id)))
              (if (null session-id)
                  2
                (princ (format "SESSION %s\n" session-id))
                (agent-task--prompt session-id task)
                (let ((done (agent-task--wait timeout)))
                  (unless done
                    (princ "TIMEOUT cancelling\n")
                    (agent-task--send
                     (list :jsonrpc "2.0" :method "session/cancel"
                           :params (list :sessionId session-id)))
                    (accept-process-output nil 3))
                  (agent-task--summary session-id task start)
                  (if done 0 3)))))))))))

(let ((code (agent-task--main)))
  (when (process-live-p agent-task--proc)
    (delete-process agent-task--proc))
  (when (and code (/= code 0))
    (kill-emacs code)))

(provide 'agent-task)
;;; agent-task.el ends here
