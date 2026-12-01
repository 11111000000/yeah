;;; check-the-server-does-not-spin-on-a-served-request.el --- a served server waits -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A server that has served a request must then wait: the turn of the model
;; ran, the tools settled, the answer went back to the client, and the pipe
;; of the client stays open -- and the server waits.  The defect of
;; 2026-11-16 burned half a core while the provider was silent, and the
;; check of it holds the idle server against the bound of one per cent of a
;; core.  What nobody has measured yet is the server **after a served
;; request**: the spin the live run met was on the path of the request
;; itself.
;;
;; The canary here serves a request whose transport answers: the turn runs
;; the whole road of the kernel -- the tools are dispatched, the journal is
;; written, the answer goes back -- and then the check holds two things
;; against their bounds.  The served turn itself must cost under its bound
;; of CPU, and the idle that follows it, with the pipe open, must stay under
;; one per cent of a core over the window of the check.
;;
;; The ticks are read out of the stat file of the process, the way the
;; defect itself was measured, by the reader of the kernel (lib/yeah-proc.el).
;;
;; The transport of the canary is a fake one, and the boundary of the claim
;; says so: what the canary proves is the kernel and the wire of the server
;; on the path of a served request.  The client of the real provider is not
;; in it; a spin that lives in the client of the provider is caught by the
;; live run, not by this canary.

;;; Code:

(require 'json)
(require 'seq)

(require 'yeah-proc)

(defvar yeah-check--emacs
  (or (and (getenv "EMACS") (file-executable-p (getenv "EMACS"))
           (getenv "EMACS"))
      (executable-find "emacs")
      (expand-file-name "~/.nix-profile/bin/emacs"))
  "The Emacs program that runs the server of the check.")

(defvar yeah-check--root
  (or (locate-dominating-file (or load-file-name buffer-file-name default-directory)
                              "spec.json")
      (expand-file-name "../.."
                        (or (file-name-directory (or load-file-name default-directory))
                            default-directory)))
  "The root of the repository: the directory that holds `spec.json'.")

(defvar yeah-check--server nil
  "The process of the server the check measures.")

(defvar yeah-check--written ""
  "What the server wrote on its standard output so far.")

(defvar yeah-check--window 6
  "Seconds the check measures the idle of the server over.")

(defvar yeah-check--bound-percent 1
  "Per cent of a core the server may cost over the window of the check.")

(defvar yeah-check--turn-bound 2.5
  "Seconds of CPU one served turn of the canary may cost.")

(defun yeah-check--clock-ticks ()
  "Return the number of the clock ticks of the kernel in one second."
  (let ((answer (and (executable-find "getconf")
                     (with-temp-buffer
                       (condition-case nil
                           (progn (call-process "getconf" nil t nil "CLK_TCK")
                                  (string-trim (buffer-string)))
                         (error nil))))))
    (if (and answer (string-match-p "^[0-9]+$" answer))
        (string-to-number answer)
      100)))

(defun yeah-check--start-server (data-home)
  "Start the ACP server in its own Emacs process and return that process.
The provider of the server is a transport that answers: the turn runs the
whole road of the kernel and ends through the call of `finish'."
  (setq yeah-check--written "")
  (setq yeah-check--server
        (make-process
         :name "yeah-acp-served-server"
         :command (list yeah-check--emacs "-Q" "--batch"
                        "-L" (expand-file-name "lib" yeah-check--root)
                        "--eval"
                        (format "(progn (setq yeah-data-home %S) (require 'yeah-acp) (defun yeah-check--live-transport (prompt callback) (run-at-time 3 nil callback (list 'tool-call (list (list :name \"finish\") (list \"the turn of the canary is done\") (lambda (_value) nil))))) (setq yeah-acp-default-transport #'yeah-check--live-transport) (yeah-acp-serve))"
                                data-home))
         :connection-type 'pipe
         :noquery t
         :coding '(utf-8 . utf-8)
         :filter (lambda (_process chunk)
                   (setq yeah-check--written (concat yeah-check--written chunk))))))

(defun yeah-check--send (object)
  "Send OBJECT as one JSON line to the server."
  (process-send-string yeah-check--server (concat (json-serialize object) "\n")))

(defun yeah-check--messages ()
  "Return the complete messages the server wrote so far."
  (let (messages)
    (when (string-suffix-p "\n" yeah-check--written)
      (dolist (line (split-string yeah-check--written "\n" t))
        (unless (string-empty-p line)
          (push (json-parse-string line :object-type 'plist :array-type 'list)
                messages))))
    (nreverse messages)))

(defun yeah-check--await (id &optional timeout)
  "Return the response of the server to the request with ID, or nil."
  (let ((deadline (+ (float-time) (or timeout 5)))
        (answer nil))
    (while (and (null answer) (< (float-time) deadline))
      (accept-process-output yeah-check--server 0.05)
      (dolist (message (yeah-check--messages))
        (when (and (equal (plist-get message :id) id)
                   (not (plist-get message :method)))
          (setq answer message))))
    answer))

(defun yeah-check--cpu-since (pid clock ticks)
  "Return the seconds of CPU the process of PID spent since TICKS, or nil.
Nil means the reader could not say: the process is gone, and the ticks of
a process that is gone are nothing to measure."
  (let ((now (yeah-proc-ticks pid)))
    (when (and ticks now)
      (/ (- now ticks) (float clock)))))

(defun yeah-check--wait-idle (process seconds)
  "Keep the pipe of PROCESS open for SECONDS, waiting and not working."
  (let ((wall (+ (float-time) seconds)))
    (while (< (float-time) wall)
      (accept-process-output process 0.05)
      (sleep-for 0.05))))

(let* ((home (make-temp-file "yeah-acp-served" t))
       (data-home (expand-file-name "data" home))
       (failures nil))
  (make-directory data-home t)
  (unwind-protect
      (progn
        (yeah-check--start-server data-home)
        (yeah-check--send
         (list :jsonrpc "2.0" :id 1 :method "initialize"
               :params (list :protocolVersion 1)))
        (unless (yeah-check--await 1)
          (push "the server did not answer the handshake" failures))
        (yeah-check--send
         (list :jsonrpc "2.0" :id 2 :method "session/new"
               :params (list :cwd home :mcpServers nil)))
        (let* ((answer (yeah-check--await 2))
               (session-id (plist-get (plist-get answer :result) :sessionId)))
          (unless (stringp session-id)
            (push "the server did not create a session" failures))
          (when session-id
            (let* ((clock (yeah-check--clock-ticks))
                   (pid (process-id yeah-check--server))
                   (before (yeah-proc-ticks pid)))
              (if (null before)
                  (push "the server of the check is not running: it has no ticks to measure"
                        failures)
                ;; the request goes out, the transport answers, the tools
                ;; settle, and the run ends through the call of `finish'
                (yeah-check--send
                 (list :jsonrpc "2.0" :id 3 :method "session/prompt"
                       :params (list :sessionId session-id
                                     :prompt (vector (list :type "text" :text "hi")))))
                (unless (yeah-check--await 3 20)
                  (push "the server did not answer the served request: the turn did not end"
                        failures))
                (let ((turn-cpu (yeah-check--cpu-since pid clock before)))
                  (cond
                   ((null turn-cpu)
                    (push "the server of the check is gone right after the served request"
                          failures))
                   ((> turn-cpu yeah-check--turn-bound)
                    (push (format "the served turn spun: it cost %.3f seconds of CPU, the bound is %.3f"
                                  turn-cpu yeah-check--turn-bound)
                          failures))))
                ;; the answer went back and the pipe of the client stays
                ;; open: the server waits, and waiting is not working
                (let ((idle-before (yeah-proc-ticks pid)))
                  (if (null idle-before)
                      (push "the server of the check is gone before the window of the check began"
                            failures)
                    (yeah-check--wait-idle yeah-check--server yeah-check--window)
                    (let ((idle-cpu (yeah-check--cpu-since pid clock idle-before))
                          (bound (/ (* yeah-check--window yeah-check--bound-percent) 100.0)))
                      (cond
                       ((null idle-cpu)
                        (push "the server of the check is gone before the window of the check ended"
                              failures))
                       ((> idle-cpu bound)
                        (push (format "the served server spun: it cost %.3f seconds of CPU in %d seconds, the bound is %.3f"
                                      idle-cpu yeah-check--window bound)
                              failures)))))))))))
    (when (and yeah-check--server (process-live-p yeah-check--server))
      (ignore-errors (kill-process yeah-check--server)))
    (ignore-errors (delete-directory home t)))
  (dolist (failure failures)
    (message "served-spin: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))