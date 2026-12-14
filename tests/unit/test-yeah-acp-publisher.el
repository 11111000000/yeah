;;; test-yeah-acp-publisher.el --- the clients publisher of a service -*- lexical-binding: t; no-byte-compile: t -*-

;; Copyright (C) 2026  Petr Kosov
;;
;; Part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License 2.0.

;;; Commentary:

;; The count of the clients belongs to the served socket: once the serve
;; loop returns, the publisher must not tick again and write a stale
;; count over the file that the stop reads.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-acp)

(ert-deftest yeah-acp-service-publisher-cancels-with-server ()
  "The publisher stops with the server and keeps the last count only."
  (let* ((root (make-temp-file "yeah-acp-publisher" t))
         (socket (expand-file-name "publisher.sock" root))
         (server (make-network-process
                  :name "yeah-wire-socket publisher-test"
                  :server t :family 'local :service socket :noquery t))
         (publisher nil)
         (clients (expand-file-name "clients" root))
         (before nil))
    (unwind-protect
        (let ((yeah-data-home root))
          (setq publisher (yeah-acp--start-clients-publisher))
          (cl-letf (((symbol-function 'process-list)
                     (lambda () (list server))))
            (accept-process-output nil 1.1)
            (setq before (and (file-exists-p clients)
                              (string-trim
                               (with-temp-buffer
                                 (insert-file-contents clients)
                                 (buffer-string)))))
            (should (equal "1" before))
            ;; The server goes away before the publisher is stopped: a
            ;; timer that survives the server would write "0" here.
            (delete-process server)
            (yeah-acp--stop-clients-publisher publisher)
            (setq publisher nil)
            (accept-process-output nil 1.1)
            (should (equal before
                           (string-trim
                            (with-temp-buffer
                              (insert-file-contents clients)
                              (buffer-string)))))))
      (when publisher
        (yeah-acp--stop-clients-publisher publisher))
      (when (process-live-p server)
        (ignore-errors (delete-process server)))
      (ignore-errors (delete-directory root t)))))

;;; test-yeah-acp-publisher.el ends here
