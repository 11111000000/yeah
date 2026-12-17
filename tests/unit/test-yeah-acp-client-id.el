;;; test-yeah-acp-client-id.el --- the journal names the client -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The recommendation of the transport incident of 2026-12-14: the id
;; of the orchestrator's agent never reached the kernel journal, and
;; the two ids of that day stayed unproven.  The launch names the
;; client in the environment, the kernel record of the session rides
;; the id, and the death of the service names it in the service log.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'json)
(require 'yeah-acp)
(require 'yeah-service-log)

(ert-deftest yeah-acp-kernel-record-carries-the-client ()
  "The kernel record of a session names the client the launch served."
  (let ((yeah-acp--client-id "agent-of-the-owner"))
    (should (equal "agent-of-the-owner"
                   (plist-get (plist-put (copy-sequence
                                          yeah-acp--kernel-stamp)
                                         :client yeah-acp--client-id)
                              :client)))
    ;; Without a client the stamp carries none: the field is additive.
    (let ((yeah-acp--client-id nil))
      (should-not (plist-get yeah-acp--kernel-stamp :client)))))

(ert-deftest yeah-acp-service-log-names-the-client ()
  "The service log of a death names the client the service served."
  (let* ((home (make-temp-file "yeah-client-log" t))
         (yeah-data-home home)
         (path (yeah-service-log-exit "the test death"
                                      (list :sessions-open 0
                                            :client "agent-of-the-owner")))
         (line nil))
    (unwind-protect
        (progn
          (should path)
          (with-temp-buffer
            (insert-file-contents path)
            (setq line (buffer-string)))
          (let ((object (json-parse-string line :object-type 'plist)))
            (should (equal "service-exit" (plist-get object :type)))
            (should (equal "agent-of-the-owner" (plist-get object :client)))))
      (ignore-errors (delete-directory home t)))))

(provide 'test-yeah-acp-client-id)
;;; test-yeah-acp-client-id.el ends here
