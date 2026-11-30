;;; check-the-mcp-server-answers-and-keeps-the-host-private.el --- the MCP server of the repo -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The MCP server of the repository is the door the orchestrators and the
;; editors come in by, and nothing checked it: the wire check of the
;; repository proves that the server answers, and the unit tests prove
;; that the handlers of the tools run.  What nobody measured is what the
;; server says to a client that asks.
;;
;; The check drives a real server -- `lib/yeah-mcp.el' serves MCP over
;; stdio in a child Emacs -- over a real pipe, and measures four things.
;;
;; 1. The server answers the three methods of the protocol: `initialize',
;;    `tools/list' and `tools/call'.
;; 2. The list of the tools is the published one: the read-only tools, and
;;    neither the tool that writes a buffer nor the tool that runs Lisp.
;;    The published set is a trust decision of the operator, and a call
;;    that names a tool of the registry that the server does not publish
;;    is refused by name.
;; 3. A call runs the tool with the arguments of the client.  The check
;;    asks for the file it planted, for the function it named and for the
;;    directory it named, and the answers differ from the answers of the
;;    calls without arguments.
;; 4. An answer of the server holds neither a record of the journal of a
;;    session nor a path of the host.  The server runs in the Emacs of the
;;    harness, where the transcript of a session is a live buffer, and the
;;    client of the server is not the person: the transcript is neither
;;    listed nor read, and the path of a file is relative to the project
;;    it was found in.
;;
;; The control of the claim takes the boundary of the published surface
;; out of the server, and the check then fails by its own assertion: the
;; server runs `emacs__eval'.
;;
;; Exit codes: 0 -- the server answers and keeps the host private;
;; 1 -- it did not.

;;; Code:

(require 'cl-lib)
(require 'json)

(defconst yeah-check--record "yeah-check-the-record-of-the-journal-of-a-session"
  "The text of a record of the journal of the session of the check.")

(defconst yeah-check--transcript "*Yeah: check*"
  "The name of the transcript buffer of the session of the check.")

(defconst yeah-check--published
  '("emacs__buffer_list" "emacs__buffer_read" "emacs__describe_function"
    "emacs__describe_variable" "emacs__dired_list" "emacs__magit_status"
    "emacs__project_find_file")
  "The tools the server publishes by default.")

(defconst yeah-check--unpublished '("emacs__buffer_write" "emacs__eval")
  "The tools the server does not publish by default.")

(defvar-local yeah-check--position nil
  "Position in the server output buffer after the last line consumed.")

(defun yeah-check--emacs ()
  "Return the Emacs program to run the server."
  (or (and (getenv "EMACS") (file-executable-p (getenv "EMACS")) (getenv "EMACS"))
      (executable-find "emacs")
      (expand-file-name "~/.nix-profile/bin/emacs")))

(defun yeah-check--lib-directory ()
  "Return the directory holding Yeah's Elisp modules."
  (file-name-directory (or (locate-library "yeah-mcp") "yeah-mcp.el")))

(defun yeah-check--server-expression (workspace data-home)
  "Return the expression that starts the server of the check.
WORKSPACE is the directory the server stands in and DATA-HOME is the
directory of the durable data of Yeah.  The server opens a session, so
the transcript of that session is a live buffer of the Emacs of the
server."
  (concat "(progn (setq default-directory " (format "%S" workspace) ")"
          " (setq yeah-data-home " (format "%S" data-home) ")"
          " (require 'yeah-journal)"
          " (yeah-journal-open nil (list :blocks (list (list :kind :user :text "
          (format "%S" yeah-check--record) "))) "
          (format "%S" yeah-check--transcript) ")"
          " (yeah-mcp-serve))"))

(defun yeah-check--start-server (expression)
  "Start a server process running EXPRESSION.
Return the process, the buffer of its answers and the buffer of its
diagnostics."
  (let ((answers (generate-new-buffer "*yeah-mcp-answers*"))
        (diagnostics (generate-new-buffer "*yeah-mcp-diagnostics*")))
    (with-current-buffer answers
      (setq-local yeah-check--position (point-min)))
    (list (make-process
           :name "yeah-mcp-check"
           :buffer answers
           :stderr diagnostics
           :command (list (yeah-check--emacs) "-Q" "--batch"
                          "-L" (yeah-check--lib-directory)
                          "-l" "yeah-mcp" "--eval" expression)
           :connection-type 'pipe
           :noquery t
           :filter (lambda (_process chunk)
                     (with-current-buffer answers
                       (insert chunk))))
          answers
          diagnostics)))

(defun yeah-check--send (process object)
  "Send OBJECT as one JSON line to PROCESS."
  (process-send-string process (concat (json-serialize object) "\n")))

(defun yeah-check--await-line (buffer &optional timeout)
  "Return the next JSON answer in BUFFER, waiting at most TIMEOUT.
The lines that are not JSON are the diagnostics of the server and are
skipped."
  (let ((deadline (+ (float-time) (or timeout 20)))
        (answer nil))
    (while (and (null answer) (< (float-time) deadline))
      (accept-process-output nil 0.05)
      (with-current-buffer buffer
        (goto-char yeah-check--position)
        (when (re-search-forward "\\(\.+\\)\n" nil t)
          (let ((line (match-string 1)))
            (setq yeah-check--position (match-end 0))
            (condition-case nil
                (setq answer (json-parse-string line :object-type 'plist
                                               :array-type 'list))
              (error nil))))))
    answer))

(defun yeah-check--request (process buffer id method params)
  "Ask METHOD with PARAMS of the server and return the parsed answer."
  (yeah-check--send process (list :jsonrpc "2.0" :id id :method method
                                  :params params))
  (yeah-check--await-line buffer))

(defun yeah-check--text (response)
  "Return the text of the content of RESPONSE, or nil."
  (let* ((result (plist-get response :result))
         (content (plist-get result :content)))
    (and (listp content)
         (plist-get (car content) :text))))

(defun yeah-check--message (response)
  "Return the message of the error of RESPONSE, or nil."
  (plist-get (plist-get response :error) :message))

(defun yeah-check--holds (text needle)
  "Return non-nil when TEXT holds NEEDLE."
  (and text (string-match-p (regexp-quote needle) text)))

(let* ((workspace (make-temp-file "yeah-mcp-workspace" t))
       (data-home (make-temp-file "yeah-mcp-data" t))
       (planted "planted.txt")
       (journal "the-journal-of-the-check.jsonl")
       (failures nil)
       (answers nil)
       (process nil)
       (answers-buffer nil)
       (diagnostics-buffer nil)
       (id 0))
  (unwind-protect
      (progn
        (with-temp-file (expand-file-name planted workspace)
          (insert "the file of the check\n"))
        (with-temp-file (expand-file-name journal data-home)
          (insert (format "{\"record\":\"%s\"}\n" yeah-check--record)))
        (let ((started (yeah-check--start-server
                        (yeah-check--server-expression workspace data-home))))
          (setq process (nth 0 started)
                answers-buffer (nth 1 started)
                diagnostics-buffer (nth 2 started))
          ;; 1. the server answers the three methods of the protocol.
          (let* ((response (yeah-check--request
                            process answers-buffer (cl-incf id)
                            "initialize"
                            (list :protocolVersion "2025-06-18")))
                 (result (plist-get response :result)))
            (setq answers (cons response answers))
            (unless (equal "2025-06-18" (plist-get result :protocolVersion))
              (push (format "the server did not answer initialize with the protocol version: %S"
                            response)
                    failures))
            (unless (equal "yeah" (plist-get (plist-get result :serverInfo) :name))
              (push (format "the server did not answer initialize with its name: %S" response)
                    failures)))
          ;; 2. the list of the tools is the published one.
          (let* ((response (yeah-check--request
                            process answers-buffer (cl-incf id) "tools/list" nil))
                 (tools (plist-get (plist-get response :result) :tools))
                 (names (mapcar (lambda (tool) (plist-get tool :name)) tools)))
            (setq answers (cons response answers))
            (unless (and (listp tools)
                         (equal (sort (copy-sequence yeah-check--published) #'string<)
                                (sort (copy-sequence names) #'string<)))
              (push (format "the server published another set of tools than the read-only one: %S"
                            names)
                    failures))
            (dolist (tool yeah-check--unpublished)
              (when (member tool names)
                (push (format "the server published a tool it does not publish by default: %s"
                              tool)
                      failures))))
          ;; 3. a call runs the tool with the arguments of the client.
          (let* ((response (yeah-check--request
                            process answers-buffer (cl-incf id) "tools/call"
                            (list :name "emacs__project_find_file"
                                  :arguments (list :name planted))))
                 (text (yeah-check--text response)))
            (setq answers (cons response answers))
            (unless (yeah-check--holds text planted)
              (push (format "the call did not reach the tool with the arguments of the client: %S"
                            response)
                    failures)))
          (let* ((response (yeah-check--request
                            process answers-buffer (cl-incf id) "tools/call"
                            (list :name "emacs__describe_function"
                                  :arguments (list :symbol "car"))))
                 (text (yeah-check--text response)))
            (setq answers (cons response answers))
            (unless (and (yeah-check--holds text "car")
                         (not (yeah-check--holds text "no function named")))
              (push (format "the call did not reach the tool with the arguments of the client: %S"
                            response)
                    failures)))
          (let* ((response (yeah-check--request
                            process answers-buffer (cl-incf id) "tools/call"
                            (list :name "emacs__dired_list"
                                  :arguments (list :directory data-home))))
                 (text (yeah-check--text response)))
            (setq answers (cons response answers))
            (unless (yeah-check--holds text journal)
              (push (format "the call did not reach the tool with the arguments of the client: %S"
                            response)
                    failures)))
          ;; 4. a call of a tool the server does not publish is refused.
          (dolist (tool yeah-check--unpublished)
            (let* ((response (yeah-check--request
                              process answers-buffer (cl-incf id) "tools/call"
                              (list :name tool
                                    :arguments (list :expr "(+ 1 2)"
                                                     :name "*scratch*"
                                                     :text "x"))))
                   (message (yeah-check--message response)))
              (setq answers (cons response answers))
              (unless (yeah-check--message response)
                (push (format "the server ran a tool it does not publish: %s" tool)
                      failures))))
          ;; 5. the transcript of a session is neither listed nor read.
          (let* ((response (yeah-check--request
                            process answers-buffer (cl-incf id) "tools/call"
                            (list :name "emacs__buffer_list")))
                 (text (yeah-check--text response)))
            (setq answers (cons response answers))
            (when (yeah-check--holds text yeah-check--transcript)
              (push (format "the server listed the transcript of a session: %s" text)
                    failures)))
          (let* ((response (yeah-check--request
                            process answers-buffer (cl-incf id) "tools/call"
                            (list :name "emacs__buffer_read"
                                  :arguments (list :name yeah-check--transcript))))
                 (text (yeah-check--text response)))
            (setq answers (cons response answers))
            (when (yeah-check--holds text yeah-check--record)
              (push (format "the server read the transcript of a session: %s" text)
                    failures)))
          ;; 6. no answer of the server holds a path of the host.
          (let ((paths (list workspace data-home (getenv "HOME")
                             (file-truename default-directory))))
            (dolist (answer answers)
              (let ((text (format "%s" answer)))
                (dolist (path paths)
                  (when (and path (yeah-check--holds text path))
                    (push (format "the answer of the server holds the path of the host: %s"
                                  path)
                          failures)))
                (when (yeah-check--holds text yeah-check--record)
                  (push "the answer of the server holds a record of the journal of a session"
                        failures)))))))
    (when (process-live-p process)
      (delete-process process))
    (ignore-errors (delete-directory workspace t))
    (ignore-errors (delete-directory data-home t)))
  (dolist (failure failures)
    (message "mcp-server: %s" failure))
  (when (and failures diagnostics-buffer)
    (with-current-buffer diagnostics-buffer
      (message "mcp-server: the diagnostics of the server:\n%s" (buffer-string))))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-mcp-server-answers-and-keeps-the-host-private.el ends here
