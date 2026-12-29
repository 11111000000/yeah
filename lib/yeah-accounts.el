;;; yeah-accounts.el --- the accounts a service runs on -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The accounts of a service are facts, not code to assemble: one file
;; names them (accounts.el -- code a person reads, git carries, and no
;; secret lives in it), one file holds the secrets (keys.env, mode
;; 0600, outside every repository), and one registered provider turns
;; each account into the backend object of the transport in force.
;;
;; This module is deliberately neutral.  It requires no gptel and no
;; other transport: the transport layer registers a provider -- a
;; function that builds a backend from an account and a key, and a
;; function that probes a backend with one model -- and every consumer
;; (the service init, the wizard, the plugin) speaks only this
;; contract.  When the transport changes, the new provider module
;; registers the same contract and this module stands unchanged; the
;; checks of wave i194 prove it by running this layer in a clean Emacs
;; whose load path holds no gptel at all.
;;
;; An account spec is a plist:
;;
;;   :id       the account name; the prefix of its models ("zai_2")
;;   :kind     the API dialect as a symbol (openai-responses, ...)
;;   :auth     optional; :key (default) requires a key, :none serves a
;;             local or self-hosted endpoint without one
;;   :host     the API host ("api.z.ai")
;;   :endpoint the API endpoint ("/api/v1/responses")
;;   :models   the model names, as strings
;;   :key-env  the environment variable that names the key
;;
;; The kinds are dialects of the providers' own APIs, not concepts of
;; a transport: the accounts file survives the day gptel leaves.
;;
;; An account without a resolvable key is skipped: a client is never
;; offered what the transport cannot run.  The routes carry the account
;; prefix ("zai_2/glm-5.3-flash") and land in `yeah-model-backends',
;; the one list of routes the kernel already speaks.

;;; Code:

(require 'yeah-model)

(defgroup yeah-accounts nil
  "The accounts a Yeah service runs on."
  :group 'yeah)

(defvar yeah-accounts-specs nil
  "The account specs of the service, as the accounts file wrote them.
A list of plists; `yeah-accounts-install' turns them into routes.")

(defvar yeah-accounts--provider nil
  "The provider the transport layer registered.
A plist (:build FN :probe FN): BUILD takes (SPEC KEY) and answers an
opaque backend; PROBE takes (BACKEND SPEC MODEL) and answers for one
model.  A service without a registered provider refuses to build or
probe instead of pretending.")

(defun yeah-accounts-register-provider (build probe)
  "Register BUILD and PROBE as the provider of the accounts layer.
BUILD answers the backend of (SPEC KEY); PROBE answers the probe of
\(BACKEND SPEC MODEL).  Registering again replaces: one service speaks
to one transport."
  (setq yeah-accounts--provider (list :build build :probe probe)))

(defun yeah-accounts-config-dir ()
  "Return the standard configuration directory of Yeah."
  (expand-file-name ".config/yeah/" (expand-file-name "~")))

(defun yeah-accounts-key-env-name (id)
  "Return the environment variable that names the key of account ID.
The rule is the one the launch of the plugin already speaks: the
identifier in upper case, every non-alphanumeric character one
underscore, under YEAH_ACP_ACCOUNT_ with _KEY at the end."
  (concat "YEAH_ACP_ACCOUNT_"
          (replace-regexp-in-string "[^A-Za-z0-9]" "_" (upcase id))
          "_KEY"))

(defun yeah-accounts-read-keys (file)
  "Read the keys file FILE; return its entries as an alist.
A line is KEY=VALUE; an export prefix and one wrapping pair of quotes
are stripped; a comment line and a blank line are skipped.  An empty
value stays empty -- an empty value means the absence of the key."
  (let ((entries nil))
    (when (and file (file-exists-p file))
      (with-temp-buffer
        (insert-file-contents file)
        (dolist (line (split-string (buffer-string) "\n" t))
          (let ((body (string-trim line)))
            (when (string-prefix-p "export " body)
              (setq body (string-trim (substring body 7))))
            (unless (or (string-empty-p body) (eq (aref body 0) ?#))
              (let ((equals (string-search "=" body)))
                (when (and equals (> equals 0))
                  (let ((name (string-trim (substring body 0 equals)))
                        (value (string-trim (substring body (1+ equals)))))
                    (when (and (>= (length value) 2)
                               (or (and (eq (aref value 0) ?\")
                                        (eq (aref value (1- (length value))) ?\"))
                                   (and (eq (aref value 0) ?')
                                        (eq (aref value (1- (length value))) ?'))))
                      (setq value (substring value 1 (1- (length value)))))
                    (push (cons name value) entries)))))))))
    (nreverse entries)))

(defun yeah-accounts-key-of (spec keys)
  "Return the key of SPEC: the process environment first, KEYS after.
Nil or empty names no key."
  (let* ((name (plist-get spec :key-env))
         (from-env (and name (not (string-empty-p name)) (getenv name)))
         (from-file (and name (alist-get name keys nil nil #'equal))))
    (cond ((and from-env (not (string-empty-p from-env))) from-env)
          ((and from-file (not (string-empty-p from-file))) from-file)
          (t nil))))

(defun yeah-accounts--auth (spec)
  "Return the explicit authentication kind of SPEC.
An absent `:auth' is `:key`, the compatibility default.  `:none' is the
explicit keyless account of a local or self-hosted service.  Any other
value refuses instead of being treated as a keyless account."
  (let ((auth (or (plist-get spec :auth) :key)))
    (unless (memq auth '(:key :none))
      (user-error
       "yeah-accounts: account %S names unknown :auth %S; use :key or :none"
       (plist-get spec :id) auth))
    auth))

(defun yeah-accounts-build (specs keys)
  "Turn SPECS and KEYS into the routes of `yeah-model-backends'.
Each route is a plist (:name \"id/model\" :backend BACKEND :model
MODEL-SYMBOL); the backend comes from the registered provider's build.
An account with the default `:auth :key' and no nonempty key is skipped:
the client is never offered what the transport cannot run.  An account
with `:auth :none' builds its routes without a secret, which is the road
of a local or self-hosted endpoint.  An unknown `:auth' refuses by name."
  (unless yeah-accounts--provider
    (user-error "yeah-accounts: No provider registered; the transport layer registers one before accounts build"))
  (let ((build (plist-get yeah-accounts--provider :build))
        (routes nil))
    (dolist (spec specs)
      (let* ((auth (yeah-accounts--auth spec))
             (key (yeah-accounts-key-of spec keys))
             (install
              (lambda (account-key)
                (let ((backend (funcall build spec account-key)))
                  (dolist (model (plist-get spec :models))
                    (push (list :name (concat (plist-get spec :id) "/" model)
                                :backend backend
                                :model (intern model))
                          routes))))))
        (pcase auth
          (:key
           (when (and key (not (string-empty-p key)))
             (funcall install key)))
          (:none
           (funcall install nil)))))
    (nreverse routes)))

(defun yeah-accounts-install (&optional keys-file)
  "Build the routes of `yeah-accounts-specs' and install them.
KEYS-FILE names where the secrets live; nil uses the default place.
The routes land in `yeah-model-backends' -- the one list the kernel
reads.  Return the number of the routes."
  (let* ((file (or keys-file
                   (expand-file-name "keys.env" (yeah-accounts-config-dir))))
         (routes (yeah-accounts-build
                  yeah-accounts-specs (yeah-accounts-read-keys file))))
    (setq yeah-model-backends routes)
    (length routes)))

(defun yeah-accounts--spec-text (spec)
  "Return the printed literal of one account SPEC.
The literal is the plist itself: inside the quoted list of the
accounts file it reads back as exactly this plist."
  (prin1-to-string spec))

(defun yeah-accounts--file-text (specs keys-file)
  "Return the text of the accounts file for SPECS and KEYS-FILE.
The file is code a person reads and git carries, and no secret is in
it: the keys live in KEYS-FILE, which this file only names."
  (concat
   ";;; accounts.el --- the accounts of a Yeah service -*- lexical-binding: t; -*-\n"
   ";; Generated by yeah-accounts (format 1).  Regenerate with the\n"
   ";; wizard instead of editing by hand: this file is the output.\n"
   ";; The keys live in " keys-file " (mode 0600), never in this file.\n\n"
   "(require 'yeah-accounts)\n\n"
   "(setq yeah-accounts-specs\n"
   "      '(\n"
   (mapconcat (lambda (spec)
                (concat "        " (yeah-accounts--spec-text spec) "\n"))
              specs "")
   "        ))\n\n"
   "(yeah-accounts-install " (prin1-to-string keys-file) ")\n"))

(defun yeah-accounts-write (specs keys dir)
  "Write the accounts file and the keys file of SPECS and KEYS into DIR.
DIR is created when needed.  The keys file carries the entries of KEYS
\(the car of each entry names the environment variable) and lands with
mode 0600.  Return the files written: the accounts file first, the
keys file second."
  (let* ((dir (file-name-as-directory dir))
         (accounts (expand-file-name "accounts.el" dir))
         (keys-file (expand-file-name "keys.env" dir)))
    (make-directory dir t)
    (with-temp-buffer
      (insert (yeah-accounts--file-text specs keys-file))
      (write-region (point-min) (point-max) accounts nil 'silent))
    (with-temp-buffer
      (dolist (entry keys)
        (insert (format "%s=%s\n" (car entry) (cdr entry))))
      (write-region (point-min) (point-max) keys-file nil 'silent))
    (set-file-modes keys-file #o600)
    (list accounts keys-file)))

(defun yeah-accounts-probe (backend spec model)
  "Probe BACKEND with one minimal request for MODEL of SPEC.
The probe of the registered provider owns the road; this wrapper owns
the contract: no provider, no probe -- the refusal names it, and a
probe failure surfaces as the error it is, never as success."
  (let ((probe (and yeah-accounts--provider
                    (plist-get yeah-accounts--provider :probe))))
    (unless probe
      (user-error "yeah-accounts: No provider registered; nothing can probe a backend"))
    (funcall probe backend spec model)))

(provide 'yeah-accounts)
;;; yeah-accounts.el ends here
