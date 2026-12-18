;;; check-the-profile-question-accepts-its-default.el --- the entry question never strands the person -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The first launch of M-x yeah asked the permissions through
;; completing-read seeded with the initial input "build", which matches
;; no candidate: RET and TAB both answered [No match] and a new user was
;; stranded in the minibuffer (the walk of 2026-12-18).  This check
;; proves three things: the question carries its default in the DEF
;; position with no initial input, so RET accepts "Build" outright; the
;; person is asked once per real start; and a call that lands on a
;; socket another process serves returns without asking -- an answer
;; that would be thrown away is a question the person pays for nothing.

;;; Code:

(require 'yeah-service)
(require 'yeah-client)
(require 'yeah-service-ui)

(defun yeah-check--await (probe &optional timeout)
  "Wait until (funcall PROBE) is non-nil, up to TIMEOUT seconds."
  (let ((deadline (+ (float-time) (or timeout 10))))
    (while (and (not (funcall probe)) (< (float-time) deadline))
      (accept-process-output nil 0.05))
    (funcall probe)))

(let* ((failures nil)
       (data-home (make-temp-file "yeah-profile" t))
       (name (format "profile-%d" (random 1000000)))
       (client nil)
       (initialized nil)
       (session-id nil)
       (asks nil)
       (calls nil)
       (yeah-service-init-file nil))
  (unwind-protect
      (cl-letf*
          (((symbol-function 'completing-read)
            (lambda (prompt collection &optional predicate require-match
                            initial-input _history def)
              (setq asks (cons (list :prompt prompt
                                     :initial initial-input
                                     :def def)
                               asks))
              (cdr (assq "Build — ask before changing the world" collection))))
           ((symbol-function 'yes-or-no-p) (lambda (&rest _) t))
           ((symbol-function 'y-or-n-p) (lambda (&rest _) nil)))
        ;; the first yeah-service starts the service: one ask, DEF set
        (yeah-service name)
        (unless (and (= (length asks) 1)
                     (null (plist-get (car asks) :initial))
                     (equal (plist-get (car asks) :def) "build"))
          (push (format "the entry question was asked %d time(s) with initial=%S def=%S"
                        (length asks)
                        (plist-get (car asks) :initial)
                        (plist-get (car asks) :def))
                failures))
        ;; the service is in the process table and answers the wire
        (setq client
              (yeah-client-connect
               (yeah-service-socket-path name)
               :on-request
               (lambda (_method _params _respond)
                 (push 'request calls))))
        (yeah-client-request client "initialize"
                             (list :protocolVersion 1)
                             (lambda (_result error)
                               (unless error (setq initialized t))))
        (unless (yeah-check--await (lambda () initialized))
          (push "the service did not answer initialize" failures))
        (when initialized
          (yeah-client-request client "session/new"
                               (list :cwd data-home :mcpServers nil)
                               (lambda (result _error)
                                 (setq session-id
                                       (plist-get result :sessionId))))
          (unless (yeah-check--await (lambda () session-id))
            (push "the service did not open the session" failures)))
        ;; a second yeah-service for a live process must not ask again
        (yeah-service name)
        (unless (= (length asks) 1)
          (push "a live service asked the profile question again" failures))
        ;; a call that lands on the served socket from a process table
        ;; that does not remember the start must not ask either: the
        ;; answer would be thrown away
        (clrhash yeah-service--processes)
        (yeah-service name)
        (unless (= (length asks) 1)
          (push "a served socket asked the profile question and would have thrown the answer away"
                failures)))
    (when client (ignore-errors (yeah-client-close client)))
    (ignore-errors (yeah-service-stop name))
    (ignore-errors (delete-directory data-home t)))
  (when failures
    (princ (format "check-the-profile-question-accepts-its-default: %s\n"
                   (string-join (nreverse failures) "; ")))
    (kill-emacs 1))
  (kill-emacs 0))

;;; check-the-profile-question-accepts-its-default.el ends here
