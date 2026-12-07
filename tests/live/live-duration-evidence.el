;;; live-duration-evidence.el --- the duration fields live -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The live evidence of wave 187: a real model, on the merged code,
;; runs two bash jobs and then reads the journal of its own session
;; with the `journal-query' tool -- the sensor the loop eats its food
;; with.  The harness side of this script then measures the journal by
;; its fields: every bash `tool-end' must carry `exit_code' and
;; `duration_ms', the model must have called `journal-query' itself,
;; and no command the model ran may name python -- the counting is
;; done by the fields of the schema, not by a script of another
;; language.
;;
;; The configuration comes from the environment, so that no key is ever
;; written into this repository:
;;
;;   YEAH_TEST_KEY    the API key; without it the check skips
;;   YEAH_TEST_HOST   the API host, for example api.minimax.io
;;   YEAH_TEST_ENDPOINT the API endpoint path, default /v1/chat/completions
;;   YEAH_TEST_MODEL  the model, for example MiniMax-M3.1-Flash
;;
;; Exit codes: 0 -- the evidence holds; 1 -- it does not.

;;; Code:

(require 'gptel)
(require 'gptel-openai)
(require 'cl-lib)
(require 'json)
(require 'yeah-control)
(require 'yeah-gptel)
(require 'yeah-journal-query)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-turn)

(defconst yeah-live-duration--tools
  '("bash" "journal-query" "run-status" "read" "todo_add" "todo_update"
    "todo_list")
  "The tools the task is allowed to use.")

(defun yeah-live-duration--wait (turn &optional timeout)
  "Wait for TURN to reach a terminal state and return that state."
  (let ((deadline (+ (float-time) (or timeout 600))))
    (while (and (not (yeah-turn-done turn)) (< (float-time) deadline))
      (accept-process-output nil 0.2))
    (yeah-turn-state turn)))

(defun yeah-live-duration--transport (directory)
  "Return a transport that asks the model about the work in DIRECTORY."
  (lambda (prompt callback)
    (yeah-gptel-request
     prompt
     (lambda (response &optional info)
       (funcall callback response info))
     :system
     (format "You are an agent inside Emacs, working in the directory %s. You have tools: %s. Act with the tools; do not describe what you are about to do. When the work is done and verified, call the finish tool with a summary."
             directory
             (string-join yeah-live-duration--tools ", ")))))

(defun yeah-live-duration--records (session)
  "Return the records of the journal of SESSION."
  (let ((path (plist-get session :path)))
    (with-temp-buffer
      (insert-file-contents path)
      (cl-loop for line in (split-string (buffer-string) "\n" t)
               collect (json-parse-string line
                                          :object-type 'plist
                                          :array-type 'list
                                          :null-object nil
                                          :false-object :false)))))

(defun yeah-live-duration--evidence (session)
  "Measure the journal of SESSION by its fields and report the result.
Return a failure message, or nil when the evidence holds."
  (let* ((records (yeah-live-duration--records session))
         (ends (cl-remove-if-not
                (lambda (r) (equal (plist-get r :type) "tool-end")) records))
         (bash (cl-remove-if-not
                (lambda (r) (equal (plist-get r :tool) "bash")) ends))
         (missing (cl-remove-if-not
                   (lambda (r)
                     (or (not (integerp (plist-get r :duration_ms)))
                         (not (integerp (plist-get r :exit_code)))))
                   bash))
         (durations (mapcar (lambda (r) (plist-get r :duration_ms)) bash))
         (queries (cl-remove-if-not
                   (lambda (r)
                     (and (equal (plist-get r :type) "tool-end")
                          (equal (plist-get r :tool) "journal-query")
                          (eq (plist-get r :ok) t)))
                   records))
         (requests (cl-remove-if-not
                    (lambda (r)
                      (and (equal (plist-get r :type) "tool-request")
                           (equal (plist-get r :tool) "bash")))
                    records))
         (python (cl-remove-if-not
                  (lambda (r)
                    (let ((args (or (plist-get r :args) "")))
                      (and (stringp args)
                           (string-match-p "python" args))))
                  requests))
         (refused (cl-remove-if-not
                   (lambda (r)
                     (and (equal (plist-get r :type) "tool-end")
                          (eq (plist-get r :ok) :false)))
                   records)))
    (message "live duration: tool-end records: %d" (length ends))
    (message "live duration: bash calls: %d, durations: %S"
             (length bash) durations)
    (message "live duration: journal-query calls by the model: %d"
             (length queries))
    (message "live duration: refused calls: %d" (length refused))
    (message "live duration: bash requests naming python: %d" (length python))
    (cond
     ((< (length bash) 2)
      "the model ran fewer than two bash jobs")
     (missing
      (format "%d of %d bash tool-ends miss exit_code or duration_ms"
              (length missing) (length bash)))
     ((null queries)
      "the model never called journal-query itself")
     (python
      (format "%d bash request(s) name python" (length python)))
     (t nil))))

(defun yeah-live-duration--task ()
  "Run the live task and return a failure message, or nil."
  (let* ((key (getenv "YEAH_TEST_KEY"))
         (host (or (getenv "YEAH_TEST_HOST") "api.minimax.io"))
         (endpoint (or (getenv "YEAH_TEST_ENDPOINT") "/v1/chat/completions"))
         (model (or (getenv "YEAH_TEST_MODEL") "MiniMax-M3.1-Flash"))
         (directory (make-temp-file "yeah-live-duration" t))
         (session (yeah-session-open "live-duration" directory))
         (control nil)
         (turn nil)
         (state nil)
         (failure nil))
    (unless key
      (message "live duration: skipped — no YEAH_TEST_KEY in the environment")
      (kill-emacs 0))
    (setq gptel-backend
          (gptel-make-openai "yeah-live"
            :host host
            :endpoint endpoint
            :key key
            :models (list (intern model))))
    (setq gptel-model (intern model))
    (dolist (tool yeah-live-duration--tools)
      (yeah-perm-rules-add (yeah-perm-rule-make tool "*" 'allow)))
    (setq control
          (yeah-control-new
           session
           (yeah-live-duration--transport directory)
           nil nil 3))
    (yeah-control-ask
     control
     (format "Work in %s.  Run two commands with the bash tool: first `sleep 0.4; echo first', then `echo second'.  Then call the journal-query tool (no arguments) to read the summary of this session's journal, and call it again with type tool-end to see the records of the finished tools.  Confirm from those records that the bash calls carry exit_code and duration_ms.  Then call finish with a one-sentence summary that names the two durations you saw."
             directory))
    (setq turn (yeah-control-active-turn control))
    (unless turn
      (message "live duration: the run did not start")
      (kill-emacs 1))
    (setq state (yeah-live-duration--wait turn))
    (message "live duration: model=%s host=%s state=%S" model host state)
    (unless (equal state 'completed)
      (setq failure (format "the run ended in %S" state)))
    (let ((evidence (yeah-live-duration--evidence session)))
      (when evidence (setq failure evidence)))
    failure))

(let ((failure (yeah-live-duration--task)))
  (if failure
      (progn (message "live duration: FAILED — %s" failure)
             (kill-emacs 1))
    (message "live duration: PASS — the durations are fields of the live journal, read by the loop's own tool")
    (kill-emacs 0)))

;;; live-duration-evidence.el ends here
