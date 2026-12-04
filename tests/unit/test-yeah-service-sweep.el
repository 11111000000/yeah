;;; test-yeah-service-sweep.el --- the stale socket of a service -*- lexical-binding: t; no-byte-compile: t -*-

;; Copyright (C) 2026  Petr Kosov
;;
;; Part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License 2.0.

;;; Commentary:

;; A service that died hard leaves the file of its socket on disk, and
;; a server cannot bind a path that is still there.  The start sweeps
;; such a file, the client that meets one waits instead of dying, and
;; a socket somebody serves is never swept and never served twice.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-client)
(require 'yeah-service)

(defun yeah-test-sweep--dead-socket (dir name)
  "Create in DIR a socket file NAME whose server is gone; return its path."
  (let* ((socket (expand-file-name name dir))
         (server (make-network-process
                  :name "yeah-sweep-stand"
                  :server t :family 'local :service socket :noquery t)))
    (delete-process server)
    (should (file-exists-p socket))
    socket))

(ert-deftest yeah-client-open-connection-answers-nil-on-a-refused-socket ()
  "A connection refused is not ready, and it is not a death."
  (let ((dir (make-temp-file "yeah-sweep-client" t)))
    (unwind-protect
        (let ((socket (yeah-test-sweep--dead-socket
                       dir "yeah-sweep-client.sock")))
          (should-not (yeah-client--open-connection socket)))
      (ignore-errors (delete-directory dir t)))))

(ert-deftest yeah-service-socket-listens-knows-a-live-from-a-dead-socket ()
  "The probe answers t only for a socket somebody serves."
  (let ((dir (make-temp-file "yeah-sweep-probe" t)))
    (unwind-protect
        (let* ((dead (yeah-test-sweep--dead-socket dir "yeah-sweep-dead.sock"))
               (live (expand-file-name "yeah-sweep-live.sock" dir))
               (server (make-network-process
                        :name "yeah-sweep-stand"
                        :server t :family 'local :service live :noquery t)))
          (should-not (yeah-service--socket-listens-p dead))
          (should (yeah-service--socket-listens-p live))
          (delete-process server))
      (ignore-errors (delete-directory dir t)))))

(ert-deftest yeah-service-sweep-removes-a-socket-nobody-serves ()
  "The sweep removes the file of a socket nobody is behind."
  (let ((dir (make-temp-file "yeah-sweep-removes" t)))
    (unwind-protect
        (let ((socket (yeah-test-sweep--dead-socket dir "yeah-sweep-gone.sock")))
          (yeah-service--sweep-stale-socket socket)
          (should-not (file-exists-p socket)))
      (ignore-errors (delete-directory dir t)))))

(ert-deftest yeah-service-sweep-keeps-a-socket-somebody-serves ()
  "The sweep never removes the file of a live service."
  (let ((dir (make-temp-file "yeah-sweep-keeps" t)))
    (unwind-protect
        (let ((socket (expand-file-name "yeah-sweep-live.sock" dir))
              (server (make-network-process
                       :name "yeah-sweep-stand"
                       :server t :family 'local :service
                       (expand-file-name "yeah-sweep-live.sock" dir)
                       :noquery t)))
          (yeah-service--sweep-stale-socket socket)
          (should (file-exists-p socket))
          (delete-process server))
      (ignore-errors (delete-directory dir t)))))

(ert-deftest yeah-service-sweep-keeps-a-file-that-is-not-a-socket ()
  "A regular file at the path of a socket is not the sweep's to take."
  (let ((dir (make-temp-file "yeah-sweep-regular" t)))
    (unwind-protect
        (let ((socket (expand-file-name "yeah-sweep-regular.sock" dir)))
          (with-temp-file socket (insert "not a socket"))
          (yeah-service--sweep-stale-socket socket)
          (should (file-exists-p socket)))
      (ignore-errors (delete-directory dir t)))))

(ert-deftest yeah-service-start-answers-nil-when-the-name-is-served ()
  "A socket somebody serves is not served twice: the start answers nil."
  (let ((dir (make-temp-file "yeah-sweep-start" t)))
    (unwind-protect
        (cl-letf (((symbol-function 'yeah-service--socket-directory)
                   (lambda () dir)))
          (let* ((socket (yeah-service--socket-path "served"))
                 (server (make-network-process
                          :name "yeah-sweep-stand"
                          :server t :family 'local :service socket :noquery t)))
            (should (eq (yeah-service-start "served") nil))
            (should-not (gethash "served" yeah-service--processes))
            (delete-process server)))
      (ignore-errors (delete-directory dir t)))))

;;; test-yeah-service-sweep.el ends here
