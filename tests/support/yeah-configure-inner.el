;;; yeah-configure-inner.el --- the clean inner Emacs of the wizard checks -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; Runs inside a clean emacs -Q --batch whose load path holds the lib
;; of this repository and nothing else.  The scenario arrives in
;; YEAH_CONFIGURE_SCENARIO and the scratch directory in
;; YEAH_CONFIGURE_DIR.  "secret" runs the wizard's apply core with a
;; fake key and holds where the secret may live; "init" loads the
;; service init the wizard wrote, with fake gptel constructors at the
;; seam the provider contract names, and holds the routes and the
;; default.  Exit 0 -- the scenario holds; a FAIL line names what
;; broke.

;;; Code:

(require 'yeah-configure)

(defvar yeah-configure-inner--failures nil)

(defun yeah-configure-inner--fail (reason)
  (setq yeah-configure-inner--failures
        (cons reason yeah-configure-inner--failures))
  (message "FAIL %s" reason))

(defun yeah-configure-inner--check (name value expected)
  (unless (equal value expected)
    (yeah-configure-inner--fail
     (format "%s: got %S, expected %S" name value expected))))

(defun yeah-configure-inner--file-text (file)
  (with-temp-buffer
    (insert-file-contents file)
    (buffer-string)))

(defun yeah-configure-inner--sample ()
  "Apply one account to the scratch directory and return the result."
  (yeah-configure--apply-account
   :id "zai" :kind 'openai-responses :host "api.z.ai"
   :endpoint "/api/v1/responses"
   :models (list "glm-5.3-flash" "glm-5.3")
   :key "kk-wizard-secret"
   :dir (getenv "YEAH_CONFIGURE_DIR")))

(defun yeah-configure-inner--scenario-secret (dir)
  (let* ((result (yeah-configure-inner--sample))
         (accounts (plist-get result :accounts))
         (keys (plist-get result :keys))
         (init (plist-get result :init))
         (accounts-text (yeah-configure-inner--file-text accounts))
         (init-text (yeah-configure-inner--file-text init))
         (keys-text (yeah-configure-inner--file-text keys)))
    ;; The secret lives in exactly one written file: the keys file.
    (when (string-match-p "kk-wizard-secret" accounts-text)
      (yeah-configure-inner--fail "the accounts code carries the secret"))
    (when (string-match-p "kk-wizard-secret" init-text)
      (yeah-configure-inner--fail "the service init carries the secret"))
    (unless (string-match-p "kk-wizard-secret" keys-text)
      (yeah-configure-inner--fail "the keys file lost the secret"))
    (unless (string-match-p "YEAH_ACP_ACCOUNT_ZAI_KEY=kk-wizard-secret" keys-text)
      (yeah-configure-inner--fail
       "the keys file does not name the key by its environment name"))
    (yeah-configure-inner--check "keys mode" (file-modes keys) #o600)
    ;; The generated code loads back as the wizard wrote it.
    (let ((specs (yeah-configure--read-specs accounts)))
      (yeah-configure-inner--check "spec count" (length specs) 1)
      (let ((spec (car specs)))
        (yeah-configure-inner--check "spec id" (plist-get spec :id) "zai")
        (yeah-configure-inner--check "spec kind" (plist-get spec :kind)
                                     'openai-responses)
        (yeah-configure-inner--check "spec host" (plist-get spec :host)
                                     "api.z.ai")
        (yeah-configure-inner--check
         "spec key-env" (plist-get spec :key-env)
         "YEAH_ACP_ACCOUNT_ZAI_KEY")))
    (yeah-configure-inner--check
     "default" (plist-get result :default) "zai/glm-5.3-flash")
    ;; The update path: an empty key keeps the stored one, and the
    ;; account is replaced, not duplicated.
    (let ((updated (yeah-configure--apply-account
                    :id "zai" :kind 'openai :host "api.z.ai"
                    :endpoint "/api/paas/v4/chat/completions"
                    :models (list "glm-5.3-flash")
                    :key ""
                    :dir dir)))
      (unless (string-match-p "kk-wizard-secret"
                              (yeah-configure-inner--file-text
                               (plist-get updated :keys)))
        (yeah-configure-inner--fail
         "the update with an empty key lost the stored secret"))
      (yeah-configure-inner--check
       "update spec count" (length (yeah-configure--read-specs
                                    (plist-get updated :accounts)))
       1)
      (yeah-configure-inner--check
       "update kind" (plist-get (car (yeah-configure--read-specs
                                      (plist-get updated :accounts)))
                                :kind)
       'openai)
      (yeah-configure-inner--check
       "update default" (plist-get updated :default) "zai/glm-5.3-flash"))))

(defun yeah-configure-inner--scenario-init (dir)
  ;; The seam the provider contract names: the constructors of gptel.
  ;; The fakes stand where the real gptel stands in the service.
  (provide 'gptel-openai)
  (provide 'gptel-openai-responses)
  (fset 'gptel-make-openai
        (lambda (name &rest slots) (list 'backend 'openai name slots)))
  (fset 'gptel-make-openai-responses
        (lambda (name &rest slots) (list 'backend 'responses name slots)))
  (fset 'gptel-request 'ignore)
  (let* ((result (yeah-configure-inner--sample))
         (init (plist-get result :init)))
    (load init nil t)
    (yeah-configure-inner--check
     "route count" (length yeah-model-backends) 2)
    (yeah-configure-inner--check
     "first route" (plist-get (car yeah-model-backends) :name)
     "zai/glm-5.3-flash")
    (dolist (route yeah-model-backends)
      (unless (plist-get route :backend)
        (yeah-configure-inner--fail
         (format "the route %s carries no backend" (plist-get route :name)))))
    (yeah-configure-inner--check
     "default model" (default-value 'gptel-model) 'zai/glm-5.3-flash)))

(let ((scenario (getenv "YEAH_CONFIGURE_SCENARIO"))
      (dir (getenv "YEAH_CONFIGURE_DIR")))
  (cond ((string-equal scenario "secret")
         (yeah-configure-inner--scenario-secret dir))
        ((string-equal scenario "init")
         (yeah-configure-inner--scenario-init dir))
        (t
         (message "FAIL unknown scenario %S" scenario)
         (kill-emacs 2)))
  (when yeah-configure-inner--failures
    (kill-emacs 1))
  (message "PASS %s" scenario)
  (kill-emacs 0))

;;; yeah-configure-inner.el ends here
