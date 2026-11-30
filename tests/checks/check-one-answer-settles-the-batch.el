;;; check-one-answer-settles-the-batch.el --- canary for the permissions -*- lexical-binding: t; no-byte-compile: t -*-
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
;; about five calls of one batch, and the person answered five times about
;; one thing.  The answer of the person is a grant, and a grant covers the
;; work it names: the calls that wait for an answer of their own run on the
;; grant that has arrived.
;;
;; The check drives the real path -- a service over the wire -- with a model
;; that asks for three writes in one batch, and asserts three things:
;;
;; 1. the service asks three questions;
;; 2. the client answers one of them, and the other two calls run anyway:
;;    the grant of the answer covers them;
;; 3. the journal says that the two calls were allowed by the grant of the
;;    answer of the other question.
;;
;; The verdict is decided by construction: the control of the claim takes
;; the settlement away, and the check then fails by its own assertion,
;; because the two calls that wait for an answer of their own do not run.
;;
;; Exit codes: 0 -- one answer settles the batch; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-service)
(require 'yeah-client)
(load (expand-file-name "tests/support/yeah-journal-files.el") nil t)

(defun yeah-check--transport-source (data-home)
  "Return the source of the fake transport: it asks for three writes.
The three targets are inside the workspace of the session, so the grant of
the workspace covers them."
  (format "(defun yeah-check--transport (prompt callback)
      (funcall callback
               (list 'tool-call
                     (list (list :name \"write\")
                           (list %S \"one\")
                           (lambda (value) nil))
                     (list (list :name \"write\")
                           (list %S \"two\")
                           (lambda (value) nil))
                     (list (list :name \"write\")
                           (list %S \"three\")
                           (lambda (value) nil)))))"
          (expand-file-name "one.txt" data-home)
          (expand-file-name "two.txt" data-home)
          (expand-file-name "three.txt" data-home)))

(defvar yeah-check--position nil)

(defun yeah-check--next-message (buffer &optional timeout)
  "Return the next JSON line in BUFFER, or nil."
  (let ((deadline (+ (float-time) (or timeout 5)))
        (message nil))
    (while (and (null message) (< (float-time) deadline))
      (accept-process-output nil 0.05)
      (with-current-buffer buffer
        (goto-char yeah-check--position)
        (when (re-search-forward "^\\(.+\\)\n" nil t)
          (setq message (json-parse-string (match-string 1)
                                          :object-type 'plist :array-type 'list))
          (setq yeah-check--position (match-end 0)))))
    message))

(defun yeah-check--drive ()
  "Drive a service whose model asks for three writes in one batch.
Answer one question and leave the others unanswered.
Return a plist with :questions (the number of the questions the service
asked), :written (the number of the writes that ran) and :journal (the
journal of the run)."
  (let* ((data-home (make-temp-file "yeah-one-answer" t))
         (name (format "one-answer-%d" (random 1000000)))
         (buffer (generate-new-buffer "*yeah-one-answer*"))
         (connection nil)
         (client nil)
         (questions nil)
         (written 0)
         (journal ""))
    (unwind-protect
        (progn
          (yeah-service-start
           name
           (yeah-check--transport-source data-home)
           data-home "#'yeah-check--transport" t nil)
          (setq client (yeah-client-connect (yeah-service-socket-path name)))
          (setq connection (yeah-client-connection client))
          (with-current-buffer buffer
            (setq-local yeah-check--position (point-min)))
          (set-process-filter
           connection
           (lambda (_process chunk)
             (with-current-buffer buffer (insert chunk))))
          (yeah-client--send client
            (list :jsonrpc "2.0" :id 1 :method "initialize"
                  :params (list :protocolVersion 1)))
          (yeah-check--next-message buffer)
          (yeah-client--send client
            (list :jsonrpc "2.0" :id 2 :method "session/new"
                  :params (list :cwd data-home :mcpServers nil)))
          (let ((session-id
                 (plist-get (plist-get (yeah-check--next-message buffer) :result)
                            :sessionId)))
            (yeah-client--send client
              (list :jsonrpc "2.0" :id 3 :method "session/prompt"
                    :params (list :sessionId session-id
                                  :prompt (vector (list :type "text" :text "write it")))))
            ;; the questions of the batch arrive
            (let ((deadline (+ (float-time) 8)))
              (while (and (< (length questions) 3) (< (float-time) deadline))
                (let ((message (yeah-check--next-message buffer 1)))
                  (when (and message
                             (equal (plist-get message :method)
                                    "session/request_permission"))
                    (push message questions)))))
            ;; one answer, and the questions that wait are left to wait
            (when questions
              (yeah-client--send
               client
               (list :jsonrpc "2.0" :id (plist-get (car questions) :id)
                     :result (list :outcome (list :optionId "allow-session")))))
            ;; the run goes on
            (let ((deadline (+ (float-time) 10)))
              (while (< (float-time) deadline)
                (accept-process-output nil 0.05)
                (setq journal (yeah-journal-files--text data-home))
                (setq written (length (yes-check--writes journal)))))))
      (when connection (ignore-errors (delete-process connection)))
      (yeah-service-stop name)
      (ignore-errors (delete-directory data-home t)))
    (list :questions (length questions) :written written :journal journal)))

(defun yes-check--writes (journal)
  "Return the writes that ran in JOURNAL."
  (let ((writes nil))
    (dolist (line (split-string journal "\n" t))
      (when (and (string-match-p "\"type\":\"tool-end\"" line)
                 (string-match-p "\"tool\":\"write\"" line)
                 (string-match-p "\"ok\":true" line))
        (push line writes)))
    writes))

(let* ((result (yeah-check--drive))
       (questions (plist-get result :questions))
       (written (plist-get result :written))
       (journal (plist-get result :journal))
       (failures nil))
  ;; 1. The service asked the three questions of the batch.
  (unless (>= questions 3)
    (push (format "the service asked %d questions about the batch of three calls and not three"
                   questions)
          failures))
  ;; 2. One answer settled the batch: the three writes ran.
  (unless (= written 3)
    (push (format "%d of the three writes ran after one answer: the grant of the answer did not cover the calls that wait\n%s"
                   written journal)
          failures))
  ;; 3. The journal says why the two calls ran.
  (unless (string-match-p "the grant that answered the other question" journal)
    (push (format "the journal does not say that the grant of the answer covered the calls that wait\n%s"
                  journal)
          failures))
  (dolist (failure failures)
    (message "one-answer: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-one-answer-settles-the-batch.el ends here
