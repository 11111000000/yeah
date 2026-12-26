;;; check-a-refused-model-names-the-truth.el --- a refused option answers with the factual one -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The report of 2026-12-26: a client that asked for a model that no
;; session may run on kept the wrong name on its screen -- gptel showed
;; the model that actually runs, and yeah did not.  The kernel refused
;; the model honestly, but the refusal alone tells the client only that
;; its word was not taken; nothing on the wire named the model the
;; session really runs on, so an optimistic client kept the lie.
;;
;; This check starts a real ACP service on a socket, opens a session,
;; and proves three things on the wire:
;;
;; 1. `session/set_config_option' with a model that no session may run
;;    on is refused, and the refusal rides `config_option_update' that
;;    names the model the session really runs on;
;; 2. an unknown option id is refused the same way, with the same truth;
;; 3. a refused change changed nothing: the session still runs on the
;;    model it ran on before, and the refusal never reads as success.
;;
;; The verdict is decided by construction: the refusal publishes the
;; factual options before it signals, and the control of the claim takes
;; that publication out -- the refusal then arrives silent -- and the
;; check fails by its own assertion.
;;
;; No network is involved: the model of the service is a fake
;; (tests/support/yeah-acp-model.el).
;;
;; Exit codes: 0 -- every refusal names the truth; 1 -- one does not.

;;; Code:

(require 'cl-lib)

(load (expand-file-name "tests/support/yeah-acp-model.el") nil t)

(defvar yeah-check--failures nil
  "The failures this check found.")

(defun yeah-check--model-option (options)
  "Return the option of the model among the configuration OPTIONS."
  (cl-find-if (lambda (option) (equal "model" (plist-get option :category)))
              options))

(let* ((data-home (make-temp-file "yeah-refused-model" t))
       (workspace (make-temp-file "yeah-refused-model-work" t))
       (name (format "yeah-refused-model-%d" (random 1000000)))
       (client nil)
       (updates nil))
  (unwind-protect
      (progn
        (yeah-acp-model--start name data-home)
        (let ((connection (yeah-acp-client-connect (yeah-service-socket-path name))))
          (setq client (nth 0 connection)
                updates (nth 2 connection)))
        (let ((answer (yeah-acp-client-request client "initialize"
                                               (list :protocolVersion 1))))
          (unless (plist-get answer :result)
            (push "the handshake was not answered" yeah-check--failures)))
        (let* ((answer (yeah-acp-client-request
                        client "session/new"
                        (list :cwd workspace :mcpServers nil)))
               (session-id (plist-get (plist-get answer :result) :sessionId)))
          (unless (stringp session-id)
            (push "the session was not answered with a session id"
                  yeah-check--failures))
          (when (stringp session-id)
            ;; 1. a model that no session may run on
            (let ((reply (yeah-acp-client-request
                          client "session/set_config_option"
                          (list :sessionId session-id
                                :configId "model"
                                :value "model-c"))))
              (unless (plist-get reply :error)
                (push "the wire accepted a model that no session may run on"
                      yeah-check--failures))
              (let ((update (yeah-acp-client-update-of (funcall updates)
                                                       "config_option_update")))
                (unless update
                  (push "the refused model arrived without the update that names the truth"
                        yeah-check--failures))
                (when update
                  (let ((option (yeah-check--model-option
                                 (plist-get update :configOptions))))
                    (unless (and option (equal "model-a" (plist-get option :currentValue)))
                      (push (format "the update after the refusal did not name the model the session runs on: %S"
                                    (plist-get update :configOptions))
                            yeah-check--failures))))))
            ;; 2. an unknown option id
            (let ((reply (yeah-acp-client-request
                          client "session/set_config_option"
                          (list :sessionId session-id
                                :configId "weather"
                                :value "sunny"))))
              (unless (plist-get reply :error)
                (push "the wire accepted an option that no session carries"
                      yeah-check--failures))
              (let ((update (yeah-acp-client-update-of (funcall updates)
                                                       "config_option_update")))
                (unless update
                  (push "the refused option arrived without the update that names the truth"
                        yeah-check--failures))
                (when update
                  (let ((option (yeah-check--model-option
                                 (plist-get update :configOptions))))
                    (unless (and option (equal "model-a" (plist-get option :currentValue)))
                      (push (format "the update after the refused option did not name the model the session runs on: %S"
                                    (plist-get update :configOptions))
                            yeah-check--failures))))))
            ;; 3. a refused change changed nothing
            (let* ((answer (yeah-acp-client-request
                            client "session/set_config_option"
                            (list :sessionId session-id
                                  :configId "model"
                                  :value "model-b")))
                   (option (yeah-check--model-option
                            (plist-get (plist-get answer :result) :configOptions))))
              (unless (and option (equal "model-b" (plist-get option :currentValue)))
                (push "the session lost its road to change the model after the refusals"
                      yeah-check--failures)))))))
    (when client (ignore-errors (yeah-client-close client)))
    (ignore-errors (yeah-service-stop name))
    (ignore-errors (delete-directory data-home t))
    (ignore-errors (delete-directory workspace t)))
  (dolist (failure yeah-check--failures)
    (message "refused-model: %s" failure))
  (if yeah-check--failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-refused-model-names-the-truth.el ends here
