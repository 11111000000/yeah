;;; check-the-auto-profile-asks-nobody.el --- canary for the permissions -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The orchestrator runs the agent without a person at the keyboard: a
;; question that nobody answers is a question that stops the run.  The owner
;; decided on 2026-11-19 that the profile of such a run is the one that
;; allows the tools that change the world (docs/ARCHITECTURE.md D9).
;;
;; The check drives a real service over the wire with the rules of that
;; profile and proves that the client is NOT asked about a tool that changes
;; the world, and that the tool runs.  The plugin of Paseo starts the core
;; with exactly these rules, so this is the path of an agent of the
;; orchestrator.
;;
;; The verdict is decided by construction: the control of the claim takes the
;; rules of the profile away, and the check then fails by its own assertion,
;; because the client is asked about the write.
;;
;; Exit codes: 0 -- the profile asks nobody; 1 -- it asks.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-service)
(require 'yeah-client)
(require 'yeah-perm)
(load (expand-file-name "tests/support/yeah-journal-files.el") nil t)

(defun yeah-check--transport (tool)
  "Return the source of a fake transport that asks for TOOL."
  (format "(defun yeah-check--transport (prompt callback)
     (funcall callback
              (list 'tool-call
                    (list (list :name \"%s\")
                          (list \"/tmp/yeah-auto-profile-target\")
                          (lambda (value) (funcall callback \"done\"))))))"
          tool))

(defun yeah-check--decisions (data-home)
  "Return the permission effects the service recorded, in journal order."
  (let (effects)
    (dolist (file (yeah-journal-files--files data-home))
      (dolist (line (split-string (yeah-journal-files--read file) "\n" t))
        (when (string-match-p "\"type\":\"permission-decision\"" line)
          (push (plist-get (json-parse-string line :object-type 'plist)
                           :effect)
                effects))))
    (nreverse effects)))

(defun yeah-check--drive (client data-home)
  "Drive one tool call through CLIENT and return the decisions of the service."
  (let ((session-id nil))
    (yeah-client-request
     client "session/new"
     (list :cwd data-home :mcpServers nil)
     (lambda (result _error)
       (setq session-id (plist-get result :sessionId))))
    (let ((deadline (+ (float-time) 8)))
      (while (and (null session-id) (< (float-time) deadline))
        (accept-process-output nil 0.05)))
    (when session-id
      (yeah-client-request
       client "session/prompt"
       (list :sessionId session-id
             :prompt (vector (list :type "text" :text "write it")))
       (lambda (_result _error) nil)))
    (let ((deadline (+ (float-time) 8)))
      (while (and (null (yeah-check--decisions data-home))
                  (< (float-time) deadline))
        (accept-process-output nil 0.05)))
    (yeah-check--decisions data-home)))

(defun yeah-check--run (rules tool)
  "Start a service with RULES, drive one call of TOOL through it, and
return the permission decisions the service recorded."
  (let ((data-home (make-temp-file "yeah-auto-profile" t))
        (name (format "auto-perm-%d" (random 1000000)))
        (decision nil))
    (unwind-protect
        (progn
          (yeah-service-start name (yeah-check--transport tool) data-home
                             "#'yeah-check--transport" t rules)
          (let ((client
                 (condition-case err
                     (yeah-client-connect
                      (yeah-service-socket-path name))
                   (error (message "auto-profile: the service did not start: %S"
                                   err)
                          nil))))
            (when client
              (setq decision (yeah-check--drive client data-home))
              (yeah-client-close client))))
      (yeah-service-stop name)
      (ignore-errors (delete-directory data-home t)))
    decision))

(let* ((failures nil)
       ;; The rules of the profile `auto': one rule that allows every action.
       (auto (yeah-check--run (yeah-perm-profile "auto") "write"))
       ;; The same call without those rules: the client is asked.
       (asked (yeah-check--run nil "write")))
  (unless (and (member "allow" auto) (not (member "defer" auto)))
    (push (format "the client was asked about a tool that changes the world under the profile auto: %S"
                   auto)
          failures))
  (unless (and (member "defer" asked) (not (member "allow" asked)))
    (push (format "the client was not asked about the tool without the rules of the profile: %S"
                   asked)
          failures))
  (dolist (failure failures)
    (message "auto-profile: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-auto-profile-asks-nobody.el ends here
