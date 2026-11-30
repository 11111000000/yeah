;;; check-the-todo-tools-ask-nobody.el --- canary for the permissions -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A live run of the 30th of November 2026 asked the person five questions
;; about five calls of `todo_add' in one batch, and the system prompt of the
;; model tells it to keep the work visible with the todo tools.  The list of
;; the tasks of the run is a part of the journal of the run, and the journal
;; of the run is the bookkeeping of the run itself: a note the run writes to
;; itself changes nothing outside the run, and there is nothing to ask about
;; it.
;;
;; The check drives the real path -- a service over the wire -- and asserts
;; two things:
;;
;; 1. the client is not asked about the call of `todo_add', and the journal
;;    says that the call was allowed without a question;
;; 2. the client is still asked about a tool that changes the world.
;;
;; The verdict is decided by construction: the control of the claim takes
;; the journal actions out of the list, and the check then fails by its own
;; assertion, because the client is asked about the todo list.
;;
;; Exit codes: 0 -- the todo tools ask nobody; 1 -- they do.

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
                          (list \"the argument of the call\")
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

(defun yeah-check--run (tool)
  "Start a service, drive one call of TOOL through it, and return the
permission decisions the service recorded."
  (let ((data-home (make-temp-file "yeah-todo-perm" t))
        (name (format "todo-perm-%d" (random 1000000)))
        (decision nil))
    (unwind-protect
        (progn
          (yeah-service-start name (yeah-check--transport tool) data-home
                             "#'yeah-check--transport" t nil)
          (let ((client
                 (condition-case err
                     (yeah-client-connect
                      (yeah-service-socket-path name))
                   (error (message "todo-perm: the service did not start: %S"
                                   err)
                          nil))))
            (when client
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
                         :prompt (vector (list :type "text" :text "add a task")))
                   (lambda (_result _error) nil)))
                (let ((deadline (+ (float-time) 8)))
                  (while (and (null (yeah-check--decisions data-home))
                              (< (float-time) deadline))
                    (accept-process-output nil 0.05)))))
              (setq decision (yeah-check--decisions data-home))
              (yeah-client-close client)))
      (yeah-service-stop name)
      (ignore-errors (delete-directory data-home t)))
    decision))

(let* ((failures nil)
       (todo (yeah-check--run "todo_add"))
       (write (yeah-check--run "write")))
  ;; 1. The todo list of the run asks nobody.
  (unless (and (member "allow" todo) (not (member "defer" todo)))
    (push (format "the client was asked about the todo list of the run: %S" todo)
          failures))
  ;; 2. A tool that changes the world is still asked about.
  (unless (and (member "defer" write) (not (member "allow" write)))
    (push (format "the client was not asked about the tool that changes the world: %S"
                   write)
          failures))
  (dolist (failure failures)
    (message "todo-perm: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-todo-tools-ask-nobody.el ends here
