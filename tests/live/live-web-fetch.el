;;; live-web-fetch.el --- the web through a live model, end to end -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The scenario of the owner of 2026-12-09, against a real provider: the
;; model is asked to read a page over the web, and then to read the middle
;; of that page.  Two things are checked.
;;
;; 1. The call of the model reaches the run.  The live turns of that morning
;;    ended with empty answers and no tool call at all: the transport of
;;    gptel settled the request on the end of the stream, and the call of
;;    the model arrived one tick later, into a request that had already
;;    settled.  The call of the `fetch' tool must reach the client.
;; 2. The turn ends with an answer.  A turn that ends with the stop reason
;;    of a failure is a turn that died of the empty answers; the turn of a
;;    finished work ends with `end_turn'.
;;
;; The second prompt is the one the owner asked for twice: the middle of
;; the page, which the model reads with the offset and the limit of the
;; `fetch' tool.  The call of the middle must carry an offset.
;;
;; The configuration comes from the environment, so that no key is ever
;; written into this repository:
;;
;;   YEAH_TEST_KEY    the provider key; without it the check skips
;;   YEAH_TEST_HOST   the API host, for example api.z.ai
;;   YEAH_TEST_ENDPOINT the API endpoint path, default /api/v1/responses
;;   YEAH_TEST_MODEL  the model, for example glm-5.3-flash
;;
;; Exit codes: 0 -- the web works through a live model; 1 -- it does not;
;; skipped with a message when no key is configured.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-service)
(require 'yeah-client)

(defun yeah-live-web--init-form ()
  "Return the init form that gives a clean service its model.
The backend of the provider is the Responses API when the endpoint names
it: the service of the editor runs that path, and the order of the tool
call and the end of the stream is the order of that path."
  (format "(progn
            (dolist (dir (list (getenv \"YEAH_ACP_LIB\")
                                (getenv \"YEAH_ACP_GPTEL\")))
              (when (and dir (not (string-empty-p dir)))
                (add-to-list 'load-path dir)))
            (dolist (prefix '(\"gptel\" \"transient\" \"compat\"))
              (dolist (dir (file-expand-wildcards
                            (concat (expand-file-name \"~/.emacs.d/elpa/\")
                                    prefix \"-*\")))
                (add-to-list 'load-path dir)))
            (require 'gptel)
            (require 'gptel-openai)
            (require 'gptel-openai-responses)
            (let ((host (or (getenv \"YEAH_TEST_HOST\") \"api.z.ai\"))
                  (endpoint (or (getenv \"YEAH_TEST_ENDPOINT\") \"/api/v1/responses\"))
                  (model (or (getenv \"YEAH_TEST_MODEL\") \"glm-5.3-flash\")))
              (setq gptel-backend
                    (if (string-match-p \"responses\" endpoint)
                        (gptel-make-openai-responses \"yeah-live-web\"
                          :host host
                          :endpoint endpoint
                          :key (getenv \"YEAH_TEST_KEY\")
                          :models (list (intern model)))
                      (gptel-make-openai \"yeah-live-web\"
                        :host host
                        :endpoint endpoint
                        :key (getenv \"YEAH_TEST_KEY\")
                        :models (list (intern model)))))
              (setq gptel-model (intern model))))"
          ))

(defun yeah-live-web--await (probe &optional timeout)
  "Wait until (funcall PROBE) is non-nil, up to TIMEOUT seconds."
  (let ((deadline (+ (float-time) (or timeout 300))))
    (while (and (not (funcall probe)) (< (float-time) deadline))
      (accept-process-output nil 0.2))
    (funcall probe)))

(defun yeah-live-web--fetch-calls (updates)
  "Return the calls of the `fetch' tool that the notifications UPDATES carry."
  (delq nil
        (mapcar (lambda (message)
                  (let ((update (plist-get (plist-get message :params) :update)))
                    (when (and update
                               (equal "tool_call" (plist-get update :sessionUpdate))
                               (plist-get update :rawInput))
                      update)))
                updates)))

(defun yeah-live-web--url-of (call)
  "Return the url of the call CALL, or nil when it names no url."
  (let ((input (plist-get call :rawInput)))
    (or (plist-get input :url)
        (plist-get input "url"))))

(defun yeah-live-web--offset-of (call)
  "Return the offset of the call CALL, or nil when it names no offset."
  (let ((input (plist-get call :rawInput)))
    (or (plist-get input :offset)
        (plist-get input "offset"))))

(let ((failures nil))
  (unless (getenv "YEAH_TEST_KEY")
    (message "live web fetch: skipped — no YEAH_TEST_KEY in the environment")
    (kill-emacs 0))
  (let* ((directory (make-temp-file "yeah-live-web" t))
         (data-home (make-temp-file "yeah-live-web-data" t))
         (name (format "live-web-%d" (random 1000000)))
         (client nil)
         (updates nil)
         (session-id nil)
         (answer nil)
         (stop-reason nil)
         (middle-answer nil)
         (middle-stop nil))
    (unwind-protect
        (progn
          (yeah-service-start name (yeah-live-web--init-form)
                              data-home nil t nil)
          (setq client
                (yeah-client-connect
                 (yeah-service-socket-path name)
                 :timeout 30
                 :on-notification
                 (lambda (message) (push message updates))
                 :on-request
                 (lambda (method params respond)
                   (if (equal method "session/request_permission")
                       (funcall respond
                                (list :outcome
                                      (list :optionId "allow-once")))
                     (funcall respond nil)))))
          (yeah-client-request client "initialize"
                               (list :protocolVersion 1)
                               (lambda (_result _error) nil))
          (yeah-client-request client "session/new"
                               (list :cwd directory :mcpServers nil)
                               (lambda (result _error)
                                 (setq session-id
                                       (plist-get result :sessionId))))
          (unless (yeah-live-web--await (lambda () session-id) 30)
            (push "the service did not open a session" failures))
          (when session-id
            ;; The first prompt: the page.
            (yeah-client-request
             client "session/prompt"
             (list :sessionId session-id
                   :prompt
                   (vector (list :type "text"
                                 :text (concat "Read the page https://example.com "
                                               "with the fetch tool and tell me "
                                               "the first words of the page."))))
             (lambda (result error)
               (setq answer (or error result)
                     stop-reason (and result (plist-get result :stopReason)))))
            (yeah-live-web--await (lambda () answer) 300)
            (let ((calls (yeah-live-web--fetch-calls updates)))
              (unless calls
                (push (format "the model never called the fetch tool; the answer was %S"
                              stop-reason)
                      failures))
              (unless (cl-find-if (lambda (call)
                                    (equal "https://example.com"
                                           (yeah-live-web--url-of call)))
                                  calls)
                (push (format "no fetch call named the page of the prompt: %S"
                              (mapcar #'yeah-live-web--url-of calls))
                      failures)))
            (unless (equal "end_turn" stop-reason)
              (push (format "the turn of the page ended with the stop reason %S, not with an answer"
                            stop-reason)
                    failures))
            ;; The second prompt: the middle of the page.
            (yeah-client-request
             client "session/prompt"
             (list :sessionId session-id
                   :prompt
                   (vector (list :type "text"
                                 :text (concat "Now read the middle of that page: "
                                               "fetch the same url again with an "
                                               "offset and a limit, and tell me what "
                                               "is in the middle."))))
             (lambda (result error)
               (setq middle-answer (or error result)
                     middle-stop (and result (plist-get result :stopReason)))))
            (yeah-live-web--await (lambda () middle-answer) 300)
            (let ((calls (yeah-live-web--fetch-calls updates)))
              (unless (cl-find-if #'yeah-live-web--offset-of calls)
                (push (format "no fetch call of the middle carried an offset: %S"
                              (mapcar (lambda (call) (plist-get call :rawInput)) calls))
                      failures)))
            (unless (equal "end_turn" middle-stop)
              (push (format "the turn of the middle ended with the stop reason %S, not with an answer"
                            middle-stop)
                    failures))))
      (when client (yeah-client-close client))
      (yeah-service-stop name)
      (if failures
          (progn
            (message "live web fetch: the journal follows; data kept in %s"
                     data-home)
            (dolist (file (directory-files-recursively data-home "\\.jsonl\\'"))
              (unless (string-prefix-p ".#" (file-name-nondirectory file))
                (with-temp-buffer
                  (insert-file-contents file)
                  (message "%s" (buffer-string))))))
        (ignore-errors (delete-directory data-home t)))
      (ignore-errors (delete-directory directory t)))
    (dolist (failure failures)
      (message "live web fetch: %s" failure))
    (if failures
        (kill-emacs 1)
      (message "live web fetch: the web works through a live model")
      (kill-emacs 0))))

;;; live-web-fetch.el ends here
