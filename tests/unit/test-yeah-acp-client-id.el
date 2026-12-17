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

(ert-deftest yeah-acp-request-client-reads-the-provider-options ()
  "The session/new `_meta' names the client inside the provider options.
In the service placement one Emacs serves every agent of the
orchestrator: the environment of the launch names only the agent that
raised the service, and the id of every other agent rides the wire --
the adapter copies `providerOptions' of the session config into
`_meta._paseo.providerOptions' of both `session/new' and `session/load'."
  ;; Only the top-level field of the wire, no provider options: it
  ;; answers by itself.
  (should (equal "agent-top-level"
                 (yeah-acp--request-client
                  '(:_meta (:agentId "agent-top-level")))))
  ;; The path the adapter builds: `_paseo.providerOptions.yeah.agentId'.
  (should (equal "agent-from-options"
                 (yeah-acp--request-client
                  '(:_meta (:agentId "agent-top-level"
                            :_paseo (:providerOptions
                                     (:yeah (:agentId "agent-from-options"))))))))
  (should (equal "agent-from-options"
                 (yeah-acp--request-client
                  '(:_meta (:agentId "agent-top-level"
                            :_paseo (:providerOptions
                                     (:yeah (:agent_id "agent-from-options"))))))))
  ;; The options win over the top level: the per-session copy of the
  ;; adapter is the most specific name of the agent this session serves
  ;; (the two sessions of the interrupted chain of 2026-12-17 wrote this
  ;; test in two directions; one precedence survives -- the specific).
  (should (equal "other-agent"
                 (yeah-acp--request-client
                  '(:_meta (:agentId "agent-top-level"
                            :_paseo (:providerOptions
                                     (:yeah (:agentId "other-agent"))))))))
  ;; The options block is authoritative: when it names no client the
  ;; answer is nil, and the top-level field does not rescue it -- a
  ;; session whose adapter copied nothing rides the launch environment.
  (should-not (yeah-acp--request-client
               '(:_meta (:agentId "agent-top-level"
                         :_paseo (:providerOptions (:yeah (:steerer "x"))))))))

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
