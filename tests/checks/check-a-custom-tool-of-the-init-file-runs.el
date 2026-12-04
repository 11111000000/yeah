;;; check-a-custom-tool-of-the-init-file-runs.el --- the extension road -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The extension point of a clean service is the one file it loads.
;; A tool of that file is a plain Elisp function registered under a
;; name and a declared input shape, and the README documents this road
;; as the API of the v0.7 kernel registry.
;;
;; This check walks the whole road, not a piece of it: it writes an
;; init file that registers a read-only tool `note_read' and a fake
;; model that calls the tool and ends the run through `finish' with the
;; tool's result, starts a clean service pointing at that file, sends a
;; prompt, and reads the journal.  The tool must run -- its call and
;; its result are recorded -- and the result must return to the model:
;; the summary of the run is built from what the handler answered.
;;
;; The control of the claim empties the registry a run carries: the
;; call of the tool is refused, the result never happens, and this
;; check falls by its own assertion.
;;
;; Exit codes: 0 -- the road runs; 1 -- it did not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-service)
(require 'yeah-client)
(load (expand-file-name "tests/support/yeah-journal-files.el") nil t)


(defun yeah-check--emacs ()
  "Return the Emacs program that runs the service.
The service runs the same Emacs as this one: the running binary when the
platform can name it, so the check does not depend on the PATH of the
process that starts it."
  (or (and (getenv "EMACS") (file-executable-p (getenv "EMACS")) (getenv "EMACS"))
      (executable-find "emacs")
      (and (file-executable-p "/proc/self/exe") "/proc/self/exe")
      (and (file-executable-p (expand-file-name "~/.nix-profile/bin/emacs"))
           (expand-file-name "~/.nix-profile/bin/emacs"))))


(defun yeah-check--service-emacs ()
  "Bind the program of the service to the Emacs of this process."
  (setq yeah-service-emacs (yeah-check--emacs)))


(let ((failures nil)
      (yeah-check--service-emacs)
      (data-home (make-temp-file "yeah-ext" t))
      (name (format "ext-%d" (random 1000000)))
      (init-file (make-temp-file "yeah-extension-init" nil ".el"))
      (answered nil))
  (unwind-protect
      (progn
        (with-temp-file init-file
          (insert ";;; -*- lexical-binding: t; -*-
\(require 'yeah-tools)
\(yeah-tools-register
 \(list :name \"note_read\"
       :description \"Read the note of the day. Say what the note says.\"
       :input \(list \(list :name \"topic\" :type 'string\)\)
       :kind \"read\"
       :risk \"read\"
       :handler \(lambda (topic)
                  \(format \"the note says: %s\" topic\)\)\)\)
\(setq yeah-acp-default-transport
      \(lambda (_prompt callback)
        \(funcall callback
                 \(list 'tool-call
                       \(list \(list :name \"note_read\"\)
                             \(list \"extension\"\)
                             \(lambda (value)
                               \(funcall callback
                                        \(list 'tool-call
                                              \(list \(list :name \"finish\"\)
                                                    \(list \(concat \"the model read: \" value\)\)
                                                    \(lambda (_value) nil\)\)\)\)\)\)\)\)\)\)
"))
        ;; clean=t: the service has no init but this file, and the file
        ;; is the whole configuration -- the model and the tool
        (yeah-service-start name (format "(load %S)" init-file)
                            data-home nil t nil)
        (let ((client
               (yeah-client-connect (yeah-service-socket-path name))))
          (yeah-client-request client "initialize"
                               (list :protocolVersion 1)
                               (lambda (_result _error) nil))
          (yeah-client-request
           client "session/new"
           (list :cwd data-home :mcpServers nil)
           (lambda (result _error)
             (let ((session-id (plist-get result :sessionId)))
               (yeah-client-request
                client "session/prompt"
                (list :sessionId session-id
                      :prompt (vector (list :type "text" :text "read the note")))
                (lambda (result error)
                  (setq answered (or error result)))))))
          (let ((deadline (+ (float-time) 8)))
            (while (and (null answered) (< (float-time) deadline))
              (accept-process-output nil 0.05)))
          (yeah-client-close client))
        (let ((journal
               (mapconcat
                #'yeah-journal-files--read
                (yeah-journal-files--files data-home)
                "\n")))
          (unless (string-match-p "the note says: extension" journal)
            (push "the custom tool did not run: its result is not in the journal"
                  failures))
          (unless (string-match-p "note_read" journal)
            (push "the call of the custom tool is not recorded by its name"
                  failures))
          (unless (string-match-p "the model read: the note says: extension"
                                  journal)
            (push "the result of the custom tool did not return to the model"
                  failures))))
    (yeah-service-stop name)
    (ignore-errors (delete-directory data-home t))
    (ignore-errors (delete-file init-file)))
  (dolist (failure failures)
    (message "extension-init: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-custom-tool-of-the-init-file-runs.el ends here
