;;; check-the-service-outlives-its-owner-while-clients-remain.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The service of the orchestrator dies with the owner that raised it:
;; the close of the plugin closes the life socket, and the serve loop
;; ends the service the moment the owner is gone.  But the clients of
;; the service are the plugin processes of the OTHER agents, and they
;; are connected to the socket they all share: the exit log of the data
;; home counted 289 deaths of the class "killed: a signal stopped the
;; service while a client was connected" between 2026-12-15 and
;; 2026-12-19 -- the owner of the life socket went away while the work
;; of other connections was still in flight.
;;
;; The service now outlives its owner while a client is connected: the
;; stop of the serve loop asks not only whether the owner is gone, but
;; whether somebody is still connected.  The method is the production
;; one: a child Emacs serves ACP over a socket of a temporary data home
;; and watches a life socket the check owns; the check plays the owner
;; and the client.
;;
;; 1. the service stays alive with its owner gone while a client is
;;    connected;
;; 2. the service ends after the last client leaves;
;; 3. the service still ends with its owner when no client is
;;    connected -- the guard must not make a clientless service
;;    immortal.
;;
;; Every wait is bounded.  No network is involved: the server serves a
;; file socket in the temporary directory.
;;
;; Exit codes: 0 -- the service outlives its owner with clients; 1 --
;; it does not; 2 -- the tree is not where we think.

;;; Code:

(require 'cl-lib)
(require 'yeah-product)

(defconst yeah-check-life--idle 3600
  "The idle bound the child services use: the defcustom's default.")

(defun yeah-check-life--emacs ()
  "Return the Emacs program that runs the child service.
The server runs the same Emacs as this one: the running binary when
the platform can name it, so the check works where `emacs' is not on
PATH."
  (or (and (getenv "EMACS") (file-executable-p (getenv "EMACS")) (getenv "EMACS"))
      (executable-find "emacs")
      (and (file-executable-p "/proc/self/exe") "/proc/self/exe")
      (and (file-executable-p (expand-file-name "~/.nix-profile/bin/emacs"))
           (expand-file-name "~/.nix-profile/bin/emacs"))))

(defun yeah-check-life--lib-directory ()
  "Return the directory holding Yeah's Elisp modules."
  (file-name-directory (or (locate-library "yeah-acp") "yeah-acp.el")))

(defun yeah-check-life--start-service (name socket fixture project life)
  "Start the service on SOCKET over the FIXTURE data home watching LIFE.
PROJECT is the default directory of the service; NAME distinguishes
the children of one check run.  Returns the child process.
The child inherits no YEAH_LIFE_SOCKET: the life of the session that
runs the check is not the life of the child, and the LIFE argument
names the life the child watches."
  (let ((process-environment
         (cons "YEAH_LIFE_SOCKET" process-environment)))
    (make-process
     :name name
     :buffer (generate-new-buffer (concat " *" name "*"))
     :command
     (list (yeah-check-life--emacs) "-Q" "--batch"
           "-L" (yeah-check-life--lib-directory)
           "--eval"
           (format "(progn (require (quote yeah-acp)) (setq yeah-data-home %S) \
(let ((default-directory %S)) (yeah-acp-serve-socket %S nil nil nil %S)))"
                   fixture project socket life)))))

(defun yeah-check-life--open-owner (life)
  "Open the life socket LIFE: the check plays the owner of the service."
  (make-network-process
   :name "yeah-check-life-owner"
   :server t
   :family 'local
   :service life
   :noquery t))

(defun yeah-check-life--kill-owner ()
  "Close the life socket and its connections: the owner is gone.
The connections the service made to the life socket are processes of
this Emacs, named after the server that accepted them; deleting them
closes the watch of the service."
  (dolist (process (process-list))
    (when (and (string-prefix-p "yeah-check-life-owner" (process-name process))
               (process-live-p process))
      (delete-process process))))

(defun yeah-check-life--wait-socket (socket child)
  "Wait, bounded, for the SOCKET of the CHILD service to appear.
Return non-nil while the child is alive."
  (let ((deadline (+ (float-time) 20.0)))
    (while (and (not (file-exists-p socket))
                (process-live-p child)
                (< (float-time) deadline))
      (accept-process-output nil 0.1))
    (and (file-exists-p socket) (process-live-p child))))

(defun yeah-check-life--wait-dead (child seconds)
  "Wait, bounded, for the CHILD service to end; SECONDS names the bound."
  (let ((deadline (+ (float-time) seconds)))
    (while (and (process-live-p child)
                (< (float-time) deadline))
      (accept-process-output nil 0.1))
    (not (process-live-p child))))

(defun yeah-check-life--child-report (child)
  "Return what the CHILD service printed, for the failures that name it."
  (and (process-buffer child)
       (buffer-live-p (process-buffer child))
       (with-current-buffer (process-buffer child)
         (buffer-substring-no-properties (point-min) (point-max)))))

(condition-case err
    (let* ((fixture (make-temp-file "yeah-life-" t))
           (project (expand-file-name "project" fixture))
           (sessions (progn
                       (make-directory project t)
                       (let* ((yeah-data-home fixture)
                              (dir (expand-file-name
                                    "sessions"
                                    (yeah-product-session-root project))))
                         (make-directory dir t)
                         dir)))
           (sock1 (expand-file-name "serve-1.sock" fixture))
           (sock2 (expand-file-name "serve-2.sock" fixture))
           (life1 (expand-file-name "owner-1.sock" fixture))
           (life2 (expand-file-name "owner-2.sock" fixture))
           (failures nil))
      (unless (locate-library "yeah-acp")
        (kill-emacs 2))

      ;; 1 and 2. A client is connected: the service outlives the owner
      ;; and ends after the last client leaves.
      (let ((owner (yeah-check-life--open-owner life1))
            (child (yeah-check-life--start-service
                    "yeah-life-child-1" sock1 fixture project life1)))
        (if (yeah-check-life--wait-socket sock1 child)
            (let ((client (make-network-process
                           :name "yeah-check-life-client"
                           :family 'local
                           :service sock1
                           :noquery t)))
              ;; Let the service accept the connection and count it.
              (accept-process-output nil 0.5)
              (yeah-check-life--kill-owner)
              ;; Give the kernel its turns of the wait: the old service
              ;; ends within one of them.
              (accept-process-output nil 2.0)
              (unless (process-live-p child)
                (push "the service died with its owner while a client was connected"
                      failures))
              (delete-process client)
              (unless (yeah-check-life--wait-dead child 10)
                (push "the service did not end after the last client left"
                      failures)))
          (push (format "the first service never bound its socket; it said: %S"
                        (yeah-check-life--child-report child))
                failures)
          (when (process-live-p child)
            (delete-process child))))

      ;; 3. No client is connected: the service still ends with its
      ;; owner -- the guard must not make a clientless service immortal.
      (let ((owner (yeah-check-life--open-owner life2))
            (child (yeah-check-life--start-service
                    "yeah-life-child-2" sock2 fixture project life2)))
        (if (yeah-check-life--wait-socket sock2 child)
            (progn
              (accept-process-output nil 0.5)
              (yeah-check-life--kill-owner)
              (unless (yeah-check-life--wait-dead child 10)
                (push "the service stayed alive with its owner gone and no client connected"
                      failures)))
          (push (format "the second service never bound its socket; it said: %S"
                        (yeah-check-life--child-report child))
                failures)
          (when (process-live-p child)
            (delete-process child))))

      ;; The verdict.
      (dolist (failure failures)
        (message "FAIL: %s" failure))
      (delete-directory fixture t)
      (kill-emacs (if failures 1 0)))
  (error
   (message "check-the-service-outlives-its-owner-while-clients-remain: %S" err)
   (kill-emacs 1)))

;;; check-the-service-outlives-its-owner-while-clients-remain.el ends here
