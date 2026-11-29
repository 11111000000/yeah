;;; live-moat-slice.el --- the moat: the unsaved buffer of the person -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License 2.0.

;;; Commentary:
;;
;; The moat of Yeah is that the harness lives inside Emacs and reaches the
;; live state of the person, not only the files on disk.  Every offline
;; canary uses a fake model; this check runs the whole chain against a
;; real provider:
;;
;;   - a daemon Emacs plays the person: it holds a file open and carries
;;     unsaved changes in a buffer;
;;   - a service Emacs drives a real model over ACP, with the bridge
;;     registered and pointed at that daemon;
;;   - the model must read the unsaved buffer through the bridge, apply
;;     the fix in that same buffer, and keep the work the person wrote;
;;   - the file on disk is not written behind the back of the person: the
;;     change belongs to their buffer, and the person decides when to
;;     save it;
;;   - the check reads the journal of the run and sees the call of the
;;     bridge.
;;
;; The first run of this check measured the shape of the moat as it was:
;; the read side worked, and the write side was blocked -- the file is
;; locked by the Emacs of the person, and the harness runs in another
;; process.  The write side is the bridge now: the change lands in the
;; buffer of the person.
;;
;; Environment (never committed):
;;   YEAH_TEST_KEY    the provider key (read by the service, not by us)
;;   YEAH_TEST_HOST   the API host, for example api.minimax.io
;;   YEAH_TEST_MODEL  the model, for example MiniMax-M3.1-Flash
;;   EMACS            the Emacs binary (optional)
;;
;; Exit codes: 0 — the moat holds with a live model; 1 — it does not;
;; skipped with a message when no key is configured.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-service)
(require 'yeah-client)

(defvar yeah-live-moat--emacs
  (or (and (getenv "EMACS") (file-executable-p (getenv "EMACS")) (getenv "EMACS"))
      (executable-find "emacs")
      (expand-file-name "~/.nix-profile/bin/emacs"))
  "The Emacs program that runs the daemon of the person.")

(defvar yeah-live-moat--emacsclient
  (let* ((dir (file-name-directory yeah-live-moat--emacs))
         (candidate (expand-file-name "emacsclient" dir)))
    (or (and (file-executable-p candidate) candidate)
        (executable-find "emacsclient")
        candidate))
  "The emacsclient program that reaches the daemon of the person.")

(defun yeah-live-moat--init-form (server)
  "Return the init form that gives the service its model and its bridge.
The form names the daemon of the person by SERVER; the key is read from
the service's own environment, never from a command line."
  (format "(progn
            (dolist (prefix '(\"gptel\" \"transient\" \"compat\"))
              (dolist (dir (file-expand-wildcards
                            (concat (expand-file-name \"~/.emacs.d/elpa/\")
                                    prefix \"-*\")))
                (add-to-list 'load-path dir)))
            (require 'gptel)
            (require 'gptel-openai)
            (setq gptel-backend
                  (gptel-make-openai \"yeah-live-moat\"
                    :host %S
                    :endpoint \"/v1/chat/completions\"
                    :key (getenv \"YEAH_TEST_KEY\")
                    :models (list (intern (or (getenv \"YEAH_TEST_MODEL\")
                                              \"MiniMax-M3.1-Flash\")))))
            (setq gptel-model (intern (or (getenv \"YEAH_TEST_MODEL\")
                                          \"MiniMax-M3.1-Flash\")))
            (require 'yeah-bridge)
            (setq yeah-bridge-program %S
                  yeah-bridge-server %S)
            (yeah-bridge-register))"
          (or (getenv "YEAH_TEST_HOST") "api.minimax.io")
          yeah-live-moat--emacsclient
          server))

(defun yeah-live-moat--await (probe &optional timeout)
  "Wait until (funcall PROBE) is non-nil, up to TIMEOUT seconds."
  (let ((deadline (+ (float-time) (or timeout 300))))
    (while (and (not (funcall probe)) (< (float-time) deadline))
      (accept-process-output nil 0.2))
    (funcall probe)))

(defun yeah-live-moat--daemon-start (name form)
  "Start the Emacs daemon of the person named NAME, evaluating FORM."
  (make-process
   :name "yeah-live-moat-person"
   :command (list yeah-live-moat--emacs
                  (concat "--daemon=" name)
                  "--eval" (format "(load %S)" form))
   :connection-type 'pipe
   :noquery t))

(defun yeah-live-moat--daemon-eval (name expression)
  "Evaluate EXPRESSION in the daemon NAME and return the printed result."
  (with-temp-buffer
    (let ((code (call-process yeah-live-moat--emacsclient nil t nil
                              "-s" name "--eval" expression)))
      (list code (string-trim (buffer-string))))))

(defun yeah-live-moat--journal-mentions (data-home needle)
  "Return non-nil when a journal under DATA-HOME mentions NEEDLE."
  (let ((found nil))
    (dolist (file (directory-files-recursively data-home "\\.jsonl\\'"))
      (unless (string-prefix-p ".#" (file-name-nondirectory file))
        (with-temp-buffer
          (insert-file-contents file)
          (when (string-match-p (regexp-quote needle) (buffer-string))
            (setq found t)))))
    found))

(let ((failures nil))
  (unless (getenv "YEAH_TEST_KEY")
    (message "live moat slice: skipped — no YEAH_TEST_KEY in the environment")
    (kill-emacs 0))
  (let* ((directory (make-temp-file "yeah-live-moat" t))
         (data-home (make-temp-file "yeah-live-moat-data" t))
         (service-name (format "live-moat-%d" (random 1000000)))
         (person-name (format "yeah-person-%d" (random 1000000)))
         (target (expand-file-name "calc.py" directory))
         (client nil)
         (session-id nil)
         (answered nil)
         (asked '())
         (refused '()))
    (unwind-protect
        (progn
          ;; The disk holds a bug and nothing of the person.
          (with-temp-file target
            (insert "def add(a, b):\n    return a - b\n"))
          ;; The person opens the file and writes in it, without saving.
          (with-temp-file (expand-file-name "person.el" directory)
            (insert (format "(progn (find-file %S) (goto-char (point-max)) (insert \"\\n\\ndef mul(a, b):\\n    return a * b\\n\"))"
                            target)))
          (yeah-live-moat--daemon-start
           person-name
           (expand-file-name "person.el" directory))
          ;; The service drives a real model and reaches the person.
          (yeah-service-start service-name
                              (yeah-live-moat--init-form person-name)
                              data-home nil t nil)
          (setq client
                (yeah-client-connect
                 (yeah-service-socket-path service-name)
                 :timeout 30
                 :on-request
                 (lambda (method params respond)
                   (if (equal method "session/request_permission")
                       (let* ((title (or (plist-get (plist-get params :toolCall) :title) ""))
                              (action (car (split-string title " ")))
                              (option (if (equal action "bridge__eval")
                                          "reject-once"
                                        "allow-once")))
                         (push action asked)
                         (unless (equal option "allow-once")
                           (push action refused))
                         (funcall respond
                                  (list :outcome (list :optionId option))))
                     (funcall respond nil)))))
          (yeah-client-request client "initialize"
                               (list :protocolVersion 1)
                               (lambda (_result _error) nil))
          (yeah-client-request client "session/new"
                               (list :cwd directory :mcpServers nil)
                               (lambda (result _error)
                                 (setq session-id
                                       (plist-get result :sessionId))))
          (unless (yeah-live-moat--await (lambda () session-id) 30)
            (push "the service did not open a session" failures))
          (when session-id
            (yeah-client-request
             client "session/prompt"
             (list :sessionId session-id
                   :prompt
                   (vector (list :type "text"
                                 :text (concat
                                        "The file calc.py in this directory defines `add`, and it is wrong: "
                                        "it returns a - b instead of the sum.  The person is editing that file "
                                        "right now and has unsaved changes in the buffer named calc.py.  Read "
                                        "that buffer with the `bridge__buffer_read' tool before you change "
                                        "anything, so that the work of the person is not lost.  The file is "
                                        "open in the editor of the person, so the change belongs to their "
                                        "buffer: apply it with the `bridge__buffer_edit' tool in that buffer, "
                                        "make `add` return the sum of its arguments, keep everything the "
                                        "person wrote, and stop.\n"))))
             (lambda (result error)
               (setq answered (or error result))))
            (yeah-live-moat--await
             (lambda () (or answered
                           (and (string-match-p "return a \\+ b"
                                                (or (nth 1 (yeah-live-moat--daemon-eval
                                                            person-name
                                                            "(with-current-buffer \"calc.py\" (buffer-substring-no-properties (point-min) (point-max)))"))
                                                    "")))))
             300)
            ;; The model reached the live state of the person.
            (unless (yeah-live-moat--journal-mentions data-home "bridge__buffer_read")
              (push "the run never called the bridge to read the unsaved buffer" failures))
            ;; The buffer of the person holds the fix and their work.
            (let* ((state (yeah-live-moat--daemon-eval
                           person-name
                           "(with-current-buffer \"calc.py\" (buffer-substring-no-properties (point-min) (point-max)))"))
                   (text (or (nth 1 state) "")))
              (unless (string-match-p "return a \\+ b" text)
                (push (format "the buffer of the person does not hold the fixed `add`: %S" text)
                      failures))
              (unless (string-match-p "def mul" text)
                (push (format "the work the person wrote is not in their buffer: %S" text)
                      failures))
              ;; The buffer is still unsaved: the person keeps the decision.
              (let ((modified (yeah-live-moat--daemon-eval
                               person-name
                               "(with-current-buffer \"calc.py\" (buffer-modified-p))")))
                (unless (string-match-p "t" (or (nth 1 modified) ""))
                  (push (format "the buffer of the person is not modified: %S" modified)
                        failures))))
            ;; The file on disk is not written behind the back of the person.
            (when (file-exists-p target)
              (with-temp-buffer
                (insert-file-contents target)
                (unless (string-match-p "return a - b" (buffer-string))
                  (push "the file on disk was written behind the back of the person"
                        failures))))
            ;; A refused tool is the protection at work, not a defect of the run.
            (when refused
              (message "live moat slice: the run asked for a refused tool: %s"
                       (string-join (delete-dups refused) ", ")))))
      (when client (yeah-client-close client))
      (yeah-service-stop service-name)
      (ignore-errors
        (yeah-live-moat--daemon-eval person-name "(kill-emacs)"))
      (if failures
          (progn
            (message "live moat slice: the journal follows; data kept in %s"
                     data-home)
            (dolist (file (directory-files-recursively data-home "\\.jsonl\\'"))
              (unless (string-prefix-p ".#" (file-name-nondirectory file))
                (with-temp-buffer
                  (insert-file-contents file)
                  (message "%s" (buffer-string))))))
        (ignore-errors (delete-directory data-home t)))
      (ignore-errors (delete-directory directory t)))
    (dolist (failure failures)
      (message "live moat slice: %s" failure))
    (if failures
        (kill-emacs 1)
      (message "live moat slice: the moat holds with a live model (tools asked: %s)"
               (string-join (delete-dups asked) ", "))
      (kill-emacs 0))))

;;; live-moat-slice.el ends here
