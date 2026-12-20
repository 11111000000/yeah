;;; yeah-android-fetch.el --- install Yeah and gptel without git, tar or curl -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The installer of the attached placement on the Emacs application for
;; Android, where git, tar and curl do not exist
;; (docs/ANDROID-INSTALL.md §2, §5; the launch analysis lives in
;; docs/ANDROID-ATTACHED-RUN.md).  The script is one file on purpose: a
;; person downloads this file alone into a directory the application
;; can read, loads it with `M-x load-file', and runs
;; `M-x yeah-android-fetch'.  Everything else travels over
;; `url-copy-file' -- the built-in HTTP of Emacs -- one raw file of a
;; pinned revision at a time; no clone, no tarball, no MELPA.
;;
;; The pins: gptel v0.9.9.6 (the revision `install/yeah-bootstrap.el'
;; proves), compat 30.1.0.0 (the version gptel's Package-Requires
;; names), transient v0.9.4 (which satisfies gptel's minimum of
;; 0.7.8), and the yeah package of the branch this file ships in -- the
;; installer and the code it fetches are the same revision by
;; construction, and the check of the claim keeps the pinned list equal
;; to lib/ of the tree.
;;
;; On a desktop the same script is the hermetic subject of
;; tests/checks/check-android-fetch-installs-without-git-tar-or-curl.el:
;; the bases are file:// fixtures, the PATH of the child carries only
;; Emacs, and the installed tree is required clean.

;;; Code:

(require 'url)

(define-error 'yeah-android-fetch-failed
  "the fetch of Yeah failed")

(defcustom yeah-android-fetch-root "/sdcard/emacs-lisp/"
  "The root the packages are fetched into.
Under it the installer makes one directory per package and writes
init-android.el with the lines the init file of the application
needs."
  :type 'directory
  :group 'yeah)

(defvar yeah-android-fetch--base-alist nil
  "Alist of (package id . base URL) overriding the pinned bases.
The hermetic check points it at file:// fixtures; nothing else sets
it.")

(defconst yeah-android-fetch--packages
  '(((id . "yeah")
     (base . "https://raw.githubusercontent.com/11111000000/yeah/main")
     (dir . "yeah")
     (files . ("lib/yeah-acp-vocabulary.el"
               "lib/yeah-acp.el"
               "lib/yeah-agent.el"
               "lib/yeah-answer.el"
               "lib/yeah-approval-ui.el"
               "lib/yeah-approval.el"
               "lib/yeah-bridge.el"
               "lib/yeah-builtins.el"
               "lib/yeah-client.el"
               "lib/yeah-codes.el"
               "lib/yeah-configure.el"
               "lib/yeah-compact.el"
               "lib/yeah-compose.el"
               "lib/yeah-context.el"
               "lib/yeah-control.el"
               "lib/yeah-debrief.el"
               "lib/yeah-debug.el"
               "lib/yeah-delegate.el"
               "lib/yeah-delivery-health.el"
               "lib/yeah-diff.el"
               "lib/yeah-destructive.el"
               "lib/yeah-digest.el"
               "lib/yeah-disciplines.el"
               "lib/yeah-doctor-ui.el"
               "lib/yeah-edit.el"
               "lib/yeah-emacs.el"
               "lib/yeah-emcp.el"
               "lib/yeah-events.el"
               "lib/yeah-exit-writer.el"
               "lib/yeah-faces.el"
               "lib/yeah-fetch.el"
               "lib/yeah-files.el"
               "lib/yeah-git.el"
               "lib/yeah-gptel.el"
               "lib/yeah-input.el"
               "lib/yeah-journal-query.el"
               "lib/yeah-journal.el"
               "lib/yeah-json-query.el"
               "lib/yeah-layout.el"
               "lib/yeah-life.el"
               "lib/yeah-loop.el"
               "lib/yeah-markdown.el"
               "lib/yeah-mask.el"
               "lib/yeah-mcp-client.el"
               "lib/yeah-mcp-http.el"
               "lib/yeah-mcp.el"
               "lib/yeah-mode-line.el"
               "lib/yeah-model.el"
               "lib/yeah-org.el"
               "lib/yeah-perm.el"
               "lib/yeah-placement.el"
               "lib/yeah-platform.el"
               "lib/yeah-proc.el"
               "lib/yeah-process.el"
               "lib/yeah-product.el"
               "lib/yeah-refactor.el"
               "lib/yeah-result.el"
               "lib/yeah-risk.el"
               "lib/yeah-run-context.el"
               "lib/yeah-run-status.el"
               "lib/yeah-run.el"
               "lib/yeah-runtime.el"
               "lib/yeah-say.el"
               "lib/yeah-scheduler.el"
               "lib/yeah-service-log.el"
               "lib/yeah-service-ui.el"
               "lib/yeah-service.el"
               "lib/yeah-session-list.el"
               "lib/yeah-session-mcp.el"
               "lib/yeah-session.el"
               "lib/yeah-sessions.el"
               "lib/yeah-shell-guard.el"
               "lib/yeah-shell.el"
               "lib/yeah-sidebar.el"
               "lib/yeah-skill.el"
               "lib/yeah-state-diagram.el"
               "lib/yeah-state.el"
               "lib/yeah-subagent.el"
               "lib/yeah-text.el"
               "lib/yeah-todo.el"
               "lib/yeah-tools.el"
               "lib/yeah-trash.el"
               "lib/yeah-turn.el"
               "lib/yeah-ui.el"
               "lib/yeah-undo.el"
               "lib/yeah-untrusted.el"
               "lib/yeah-verify.el"
               "lib/yeah-version.el"
               "lib/yeah-wire-socket.el"
               "lib/yeah-wire.el"
               "lib/yeah-xref.el"
               "lib/yeah.el")))
    ((id . "gptel")
     (base . "https://raw.githubusercontent.com/karthink/gptel/v0.9.9.6")
     (dir . "gptel")
     (files . ("gptel-anthropic.el"
               "gptel-bedrock.el"
               "gptel-context.el"
               "gptel-gemini.el"
               "gptel-gh.el"
               "gptel-integrations.el"
               "gptel-kagi.el"
               "gptel-oauth.el"
               "gptel-ollama.el"
               "gptel-openai-extras.el"
               "gptel-openai-oauth.el"
               "gptel-openai-responses.el"
               "gptel-openai.el"
               "gptel-org.el"
               "gptel-request.el"
               "gptel-rewrite.el"
               "gptel-transient.el"
               "gptel.el")))
    ((id . "compat")
     (base . "https://raw.githubusercontent.com/emacs-compat/compat/30.1.0.0")
     (dir . "compat")
     (files . ("compat.el"
               "compat-25.el"
               "compat-26.el"
               "compat-27.el"
               "compat-28.el"
               "compat-29.el"
               "compat-30.el"
               "compat-macs.el")))
    ((id . "transient")
     (base . "https://raw.githubusercontent.com/magit/transient/v0.9.4/lisp")
     (dir . "transient")
     (files . ("transient.el"))))
  "The pinned packages: base URL, target directory and file list.
compat-tests.el of the compat tag is development material and is not
part of the pin.")

(defun yeah-android-fetch--base (pkg)
  "Return the base URL of PKG, honoring `yeah-android-fetch--base-alist'."
  (or (cdr (assoc (cdr (assq 'id pkg)) yeah-android-fetch--base-alist))
      (cdr (assq 'base pkg))))

(defun yeah-android-fetch--target (pkg file root)
  "Return the target path of FILE of PKG under ROOT."
  (expand-file-name
   (file-name-nondirectory file)
   (file-name-as-directory
    (expand-file-name (cdr (assq 'dir pkg))
                      (file-name-as-directory root)))))

(defun yeah-android-fetch-install (&optional root)
  "Fetch every pinned file into ROOT (default `yeah-android-fetch-root').
Return the list of the installed paths; signal
`yeah-android-fetch-failed' when any file of the pin failed -- a
fetch that answers success with files missing is a lie, and the
installer does not tell it.  When the fetch is whole, the init
snippet of the application is written beside the tree."
  (let* ((root (file-name-as-directory
                (or root yeah-android-fetch-root)))
         (failures nil)
         (installed nil))
    (dolist (pkg yeah-android-fetch--packages)
      (dolist (file (cdr (assq 'files pkg)))
        (let ((url (concat (yeah-android-fetch--base pkg) "/" file))
              (target (yeah-android-fetch--target pkg file root)))
          (make-directory (file-name-directory target) t)
          (condition-case err
              (progn
                (url-copy-file url target t)
                (push target installed))
            (error
             (push (format "%s: %s" url (error-message-string err))
                   failures))))))
    (setq installed (nreverse installed) failures (nreverse failures))
    (when failures
      (signal 'yeah-android-fetch-failed
              (list (format "%d of %d file(s) failed: %s"
                            (length failures)
                            (+ (length failures) (length installed))
                            (mapconcat #'identity failures "; ")))))
    (yeah-android-fetch--write-init root)
    installed))

(defun yeah-android-fetch--write-init (root)
  "Write init-android.el under ROOT and return its path."
  (let ((file (expand-file-name "init-android.el"
                                (file-name-as-directory root))))
    (with-temp-file file
      (insert (format "\
;; Generated by install/yeah-android-fetch.el on %s.
;; Add these lines to the init file of the Emacs application
;; (or load this file from it), then configure gptel and run M-x yeah.
"
                      (format-time-string "%Y-%m-%d")))
      (dolist (pkg yeah-android-fetch--packages)
        (insert (format "(add-to-list 'load-path %S)\n"
                        (file-name-as-directory
                         (expand-file-name (cdr (assq 'dir pkg))
                                           (file-name-as-directory root))))))
      (insert "\
(require 'gptel)
(require 'loaddefs)  ; gptel-make-openai and gptel-request: see below
")
      (let ((gptel-dir nil))
        (dolist (pkg yeah-android-fetch--packages)
          (when (equal (cdr (assq 'id pkg)) "gptel")
            (setq gptel-dir
                  (file-name-as-directory
                   (expand-file-name (cdr (assq 'dir pkg))
                                     (file-name-as-directory root))))))
        (when gptel-dir
          (let ((auto (expand-file-name "gptel-autoloads.el" gptel-dir)))
            (insert (format "\
;; The package autoload cookies do not process themselves in a raw
;; layout: generate and load them once, or gptel-make-openai and
;; gptel-request stay void after (require 'gptel).
(loaddefs-generate %S
                   %S)
(load %S nil t)
" gptel-dir auto auto)))))
      (insert "\
(require 'yeah)
(setq gptel-use-curl nil)  ; the application carries no curl: the built-in HTTP
;; gptel-backend, gptel-model and the key go through your usual gptel
;; configuration; then M-x yeah-doctor and M-x yeah (M-x yeah-attached
;; runs the agent in this very Emacs without trying a service).
"))
    file))

(defun yeah-android-fetch (root)
  "Install Yeah and gptel for the Emacs application under ROOT.
The interactive command of the one-file installer; see the
Commentary."
  (interactive
   (list (read-directory-name "Fetch Yeah into: "
                              yeah-android-fetch-root nil nil)))
  (let ((installed (yeah-android-fetch-install root)))
    (message "yeah-android-fetch: %d file(s) installed under %s; the init lines are in init-android.el"
             (length installed)
             (file-name-as-directory root))
    installed))

(defun yeah-android-fetch--probe-subprocess ()
  "Return a sentence about the subprocess support of this Emacs."
  (condition-case err
      (let ((buffer (generate-new-buffer " *yeah-android-fetch-probe*"))
            said)
        (unwind-protect
            (progn
              (make-process :name "yeah-android-fetch-probe"
                            :buffer buffer
                            :command '("sh" "-c" "echo ok")
                            :connection-type 'pipe)
              (accept-process-output nil 2)
              (setq said (string-trim (with-current-buffer buffer
                                        buffer-string))))
          (kill-buffer buffer))
        (if (equal said "ok")
            "subprocesses: ok"
          (format "subprocesses: broken (sh said %S)" said)))
    (error
     (format "subprocesses: broken (%s)" (error-message-string err)))))

(defun yeah-android-fetch--probe-tls ()
  "Return a sentence about the TLS of the built-in HTTP of this Emacs."
  (condition-case err
      (let ((buffer (url-retrieve-synchronously
                     "https://melpa.org/packages/archive-contents")))
        (unwind-protect
            (if (and (bufferp buffer)
                     (integerp (buffer-local-value
                                'url-http-response-status buffer))
                     (zerop (buffer-local-value
                             'url-http-response-status buffer)))
                "tls: ok (200 from melpa.org)"
              (format "tls: broken (status %S)"
                      (if (bufferp buffer)
                          (buffer-local-value
                           'url-http-response-status buffer)
                        buffer)))
          (when (bufferp buffer) (kill-buffer buffer))))
    (error
     (format "tls: broken (%s)" (error-message-string err)))))

(defun yeah-android-fetch-probe ()
  "Probe the two facts the device decides: subprocesses and TLS.
See docs/ANDROID-ATTACHED-RUN.md §6."
  (interactive)
  (let ((subprocess (yeah-android-fetch--probe-subprocess))
        (tls (yeah-android-fetch--probe-tls)))
    (message "yeah-android-fetch-probe: %s; %s" subprocess tls)
    (list subprocess tls)))

(provide 'yeah-android-fetch)
;;; yeah-android-fetch.el ends here
