;;; yeah-configure.el --- the wizard that adds a provider account -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; Part of Yeah.
;;
;; This file is part of Yeah.  It is free software under the terms of
;; the Apache License, Version 2.0.

;;; Commentary:
;;
;; `M-x yeah' runs the agent in a clean service Emacs: a batch Emacs
;; never reads the person's init, so the only road to a model is
;; `yeah-service-init-file' -- and a variable name is not a road a new
;; user can walk (the usability walk of 2026-12-18 stopped exactly
;; there).  This wizard is the road the owner's decisions of
;; 2026-12-20 named: pick the API dialect, name the account, carry the
;; key, name the models -- and the wizard writes the three files the
;; accounts layer speaks (lib/yeah-accounts.el): the accounts file
;; (declarative code, no secret), the keys file (mode 0600, outside
;; every repository) and the service init file (the provider, the
;; accounts, the default model).  The key travels only into the keys
;; file and the environment wins there; a file that holds a key is a
;; file that leaks it, so no generated code holds one.

;;; Code:

(require 'cl-lib)
(require 'yeah-accounts)

(declare-function yeah-gptel-providers-install "yeah-gptel-providers")
(declare-function yeah-gptel-providers-probe-async "yeah-gptel-providers")

(defgroup yeah-configure nil
  "The wizard that adds a provider account."
  :group 'yeah)

(defvar yeah-service-init-file)

(defconst yeah-configure--presets
  '((openai .
     (:label "openai -- OpenAI-compatible APIs (Z.ai, OpenRouter, DeepSeek, ...)"
      :host "api.z.ai"
      :endpoint "/api/paas/v4/chat/completions"
      :models "glm-5.3-flash,glm-5.3"))
    (openai-responses .
     (:label "openai-responses -- the OpenAI Responses API"
      :host "api.z.ai"
      :endpoint "/api/v1/responses"
      :models "glm-5.3-flash,glm-5.3")))
  "The API dialects the wizard offers, as kind → preset.
The defaults are the host, endpoint and models of the account the
owner's installation runs; the questions accept any values a person
types, and the presets are the road most walks.")

(defun yeah-configure--ask-kind ()
  "Ask the API dialect; return its kind symbol."
  (let* ((label (completing-read
                 "API dialect: "
                 (mapcar (lambda (entry) (plist-get (cdr entry) :label))
                         yeah-configure--presets)
                 nil t))
         (entry (cl-find label yeah-configure--presets
                         :test #'equal
                         :key (lambda (candidate)
                                (plist-get (cdr candidate) :label)))))
    (or (car entry) 'openai)))

(defun yeah-configure--ask-id ()
  "Ask the account id: the prefix of its models on the wire."
  (let ((id (string-trim (read-string "Account id: " "zai"))))
    (while (string-empty-p id)
      (setq id (string-trim (read-string "Account id (non-empty): " "zai"))))
    id))

(defun yeah-configure--read-specs (file)
  "Read the account specs of the generated accounts FILE, or nil.
The file is the wizard's own output (format 1): the specs sit in one
`(setq yeah-accounts-specs ...)' form, and reading them back needs no
evaluation and no side effect."
  (when (and file (file-exists-p file))
    (with-temp-buffer
      (insert-file-contents file)
      (let ((found nil))
        (condition-case nil
            (while t
              (let ((form (read (current-buffer))))
                (when (and (consp form) (eq (car form) 'setq)
                           (eq (cadr form) 'yeah-accounts-specs))
                  (setq found (cadr (caddr form))))))
          (end-of-file found))))))

(defun yeah-configure--init-text (keys-file accounts-file default-name)
  "Return the service init text: the provider, the accounts, the default.
The keys live in KEYS-FILE and the environment of the process wins
there; the accounts live in ACCOUNTS-FILE; the init names no key.
DEFAULT-NAME is the account-prefixed model a session runs when nobody
chose another."
  (concat
   ";;; Service init for Yeah: `yeah-service-init-file' loads this in the\n"
   ";; clean service Emacs.  The keys live in " keys-file " (mode 0600)\n"
   ";; and the environment of the process wins; this file never holds a key.\n\n"
   "(require 'yeah-gptel-providers)\n"
   "(yeah-gptel-providers-install)\n"
   "(load " (prin1-to-string accounts-file) " nil t)\n"
   (format "(setq gptel-model '%s)\n" default-name)))

(cl-defun yeah-configure--apply-account (&key id kind host endpoint models
                                               key dir (default-id id))
  "Add or update the account of ID in DIR and write the service init.
KIND, HOST, ENDPOINT and MODELS describe the account; KEY, when
non-empty, replaces the stored key of the account, and an empty KEY
keeps the stored one.  DEFAULT-ID names the account whose first model
becomes the model a session runs when nobody chose another.  The
wizard writes the accounts file, the keys file and the service init
file, and returns a plist `(:accounts :keys :init :default)'."
  (let* ((keys-file (expand-file-name "keys.env" dir))
         (accounts-file (expand-file-name "accounts.el" dir))
         (spec (list :id id :kind kind :host host :endpoint endpoint
                     :models models :key-env (yeah-accounts-key-env-name id)))
         (specs (append
                 (cl-remove id (yeah-configure--read-specs accounts-file)
                            :test #'equal
                            :key (lambda (candidate) (plist-get candidate :id)))
                 (list spec)))
         (env (yeah-accounts-key-env-name id))
         (keys (yeah-accounts-read-keys keys-file))
         (keys (if (and key (not (string-empty-p key)))
                   (cons (cons env key)
                         (cl-remove env keys :test #'equal :key #'car))
                 keys))
         (default-spec (cl-find default-id specs :test #'equal
                                :key (lambda (candidate)
                                       (plist-get candidate :id))))
         (default-name (concat default-id "/"
                               (car (plist-get default-spec :models))))
         (files (yeah-accounts-write specs keys dir))
         (init (expand-file-name "service-init.el" dir)))
    (with-temp-buffer
      (insert (yeah-configure--init-text (cadr files) accounts-file default-name))
      (write-region (point-min) (point-max) init nil 'silent))
    (list :accounts (car files) :keys (cadr files) :init init
          :default default-name)))

;;;###autoload
(defun yeah-configure-model ()
  "Wizard: add or update a provider account for `M-x yeah'.
Asks the API dialect, the host and endpoint, the account id, the key
and the models; the key travels only into the keys file of mode 0600,
and no generated code holds it.  Writes the accounts file, the keys
file and the service init file, sets `yeah-service-init-file' for
this session, and names what is next: `M-x yeah' starts the agent,
`M-x yeah-doctor' checks the road, `M-x yeah-configure-probe' asks
the provider itself."
  (interactive)
  (let* ((kind (yeah-configure--ask-kind))
         (preset (cdr (assq kind yeah-configure--presets)))
         (host (string-trim
                (read-string "API host: " (plist-get preset :host))))
         (endpoint (string-trim
                    (read-string "API endpoint: " (plist-get preset :endpoint))))
         (id (yeah-configure--ask-id))
         (key (read-passwd
               (format "API key for %s (empty keeps the stored key): " id)))
         (models (split-string
                  (read-string "Models, comma separated: "
                               (plist-get preset :models))
                  "," t "[ \t]+"))
         (dir (yeah-accounts-config-dir))
         (others (cl-remove id (yeah-configure--read-specs
                                (expand-file-name "accounts.el" dir))
                            :test #'equal
                            :key (lambda (candidate)
                                   (plist-get candidate :id))))
         (default-id (if others
                         (completing-read
                          (format "Default account, whose first model a new session runs (%s is new): " id)
                          (cons id (mapcar
                                    (lambda (candidate)
                                      (plist-get candidate :id))
                                    others))
                          nil t id)
                       id))
         (result (yeah-configure--apply-account
                  :id id :kind kind :host host :endpoint endpoint
                  :models models :key key :dir dir :default-id default-id)))
    (customize-set-variable 'yeah-service-init-file (plist-get result :init))
    (message
     (concat "Wrote %s, %s and %s; the service init is set for this session "
             "(customize-save-variable keeps it).  A session starts on %s.  "
             "Next: M-x yeah starts the agent, M-x yeah-doctor checks the road, "
             "M-x yeah-configure-probe asks the provider itself.")
     (plist-get result :accounts) (plist-get result :keys)
     (plist-get result :init) (plist-get result :default)))
  nil)

;;;###autoload
(defun yeah-configure-probe ()
  "Ask the provider itself: one minimal request on a chosen account route.
The probe runs without waiting: the answer arrives in the echo area
when the provider answers, and a refusal arrives as the refusal it
is -- never as a success."
  (interactive)
  (let* ((names (yeah-model-names))
         (name (completing-read "Probe which model: " names nil t))
         (route (and name (not (string-empty-p name)) (yeah-model-route name))))
    (unless route
      (user-error
       "yeah-configure: The probe asks an account route; %S runs on the service backend or names nothing"
       name))
    (require 'yeah-gptel-providers)
    (unless yeah-accounts--provider
      (yeah-gptel-providers-install))
    (yeah-gptel-providers-probe-async
     (plist-get route :backend)
     (list :id name)
     (plist-get route :model)
     (lambda (result _info)
       (if (consp result)
           (message "yeah-configure: the probe of %s failed: %s" name (cdr result))
         (message "yeah-configure: the probe of %s answered: %s" name result))))
    (message "yeah-configure: the probe of %s is on its way; the answer lands in the echo area"
             name)))

(provide 'yeah-configure)
;;; yeah-configure.el ends here
