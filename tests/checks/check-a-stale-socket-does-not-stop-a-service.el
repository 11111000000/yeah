;;; check-a-stale-socket-does-not-stop-a-service.el --- a stale socket does not stop a service -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A service that died hard left the file of its socket on disk: the
;; install of a merged core kills the service of the previous code,
;; and a kill that no unwind survives leaves the file.  On the code
;; before this repair the next start was then dead forever: the server
;; of the child could not bind a path that was still there, the child
;; died of an address already in use, and the client of the editor
;; died on the first touch of the file with "make client process
;; failed: Connection refused".  The person removed the file by hand.
;;
;; The repair is two decisions.  The client reads a refused connection
;; as "not ready" -- the same answer it already gave for a file that
;; is gone -- and waits instead of dying.  The start sweeps a file
;; nobody serves before it raises the server, and a socket somebody
;; serves is answered with nil and never served twice.
;;
;; This check is the proof of that repair, and it must be able to fail:
;;
;;   1. the client that meets a socket whose file sits on disk with
;;      nobody behind it answers nil, and no error is raised;
;;   2. the start sweeps the stale file and raises the service: the
;;      client connects, so the server bound the path;
;;   3. a name whose socket is already served is answered with nil --
;;      the service of the name is not raised twice.
;;
;; The second is the one that fails on the code before the repair and
;; under the control of the claim: without the sweep the child dies of
;; an address already in use, the socket never listens, and the client
;; that waits for it says there is no service on it.
;;
;; Exit codes: 0 -- the start survives a stale socket; 1 -- it did not.

;;; Code:

(require 'cl-lib)
(require 'yeah-client)
(require 'yeah-service)

(defvar yeah-check--failures nil
  "The failures this check found.")

(defun yeah-check--call (thunk)
  "Call THUNK and return a cons of the outcome and the answer.
The outcome is `ok' when the call answered and `error' when it raised."
  (condition-case err
      (cons 'ok (funcall thunk))
    (error (cons 'error err))))

(let* ((name (format "stale-%d-%d" (emacs-pid) (random 1000000)))
       (socket (yeah-service-socket-path name)))
  (unwind-protect
      (progn
        ;; the stale file: a server bound it, then died hard
        (let ((server (make-network-process
                       :name "yeah-check-stale-stand"
                       :server t :family 'local :service socket :noquery t)))
          (delete-process server))
        (unless (file-exists-p socket)
          (push "the stand could not leave a stale socket file behind"
                yeah-check--failures))
        ;; 1. the client answers nil on a refused socket
        (let ((result (yeah-check--call
                       (lambda () (yeah-client--open-connection socket)))))
          (cond
           ((not (eq 'ok (car result)))
            (push (format "the client died on the refused socket: %S" (cdr result))
                  yeah-check--failures))
           ((not (null (cdr result)))
            (push (format "the client answered %S for a socket nobody serves"
                          (cdr result))
                  yeah-check--failures))))
        ;; 2. the start sweeps the stale file and raises the service
        (yeah-service-start name)
        (let ((result (yeah-check--call
                       (lambda () (yeah-client-connect socket :timeout 30)))))
          (cond
           ((not (eq 'ok (car result)))
            (push (format "the start did not raise a service on a stale path: %S"
                          (cdr result))
                  yeah-check--failures))
           ((null (cdr result))
            (push "the start did not raise a service on a stale path"
                  yeah-check--failures))
           (t (yeah-client-close (cdr result)))))
        ;; 3. a name that is already served is not served twice
        (remhash name yeah-service--processes)
        (let ((result (yeah-check--call
                       (lambda () (yeah-service-start name)))))
          (cond
           ((not (eq 'ok (car result)))
            (push (format "the start of a served name raised: %S" (cdr result))
                  yeah-check--failures))
           ((not (null (cdr result)))
            (push (format "the start of a served name answered %S and not nil"
                          (cdr result))
                  yeah-check--failures)))))
    (yeah-service-stop name))
  (dolist (failure yeah-check--failures)
    (message "stale-socket: %s" failure))
  (if yeah-check--failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-stale-socket-does-not-stop-a-service.el ends here
