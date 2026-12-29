;;; yeah-accounts-inner.el --- the clean inner Emacs of the accounts checks -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; Runs inside a clean emacs -Q --batch whose load path holds the lib of
;; this repository and nothing else -- no gptel, no transport.  The
;; scenario arrives in YEAH_ACCOUNTS_SCENARIO and the scratch directory
;; in YEAH_ACCOUNTS_DIR.  "full" writes the accounts file, loads it
;; back, and reads the routes; "keyless" builds a keyed and a keyless
;; account and reads what survived.  Exit 0 -- the scenario holds; a
;; FAIL line names what broke.

;;; Code:

(require 'yeah-accounts)

(defvar yeah-accounts-inner--failures nil)

(defun yeah-accounts-inner--fail (reason)
  (setq yeah-accounts-inner--failures (cons reason yeah-accounts-inner--failures))
  (message "FAIL %s" reason))

(defun yeah-accounts-inner--check (name value expected)
  (unless (equal value expected)
    (yeah-accounts-inner--fail
     (format "%s: got %S, expected %S" name value expected))))

(defun yeah-accounts-inner--hermetic-environment ()
  "Return the process environment stripped of every account variable."
  (delq nil (mapcar (lambda (entry)
                      (and (stringp entry)
                           (not (string-prefix-p "YEAH_ACP_ACCOUNT_" entry))
                           entry))
                    process-environment)))

(defun yeah-accounts-inner--sample-specs ()
  (list (list :id "zai_2" :kind 'openai-responses :host "api.z.ai"
              :endpoint "/api/v1/responses"
              :models (list "glm-5.3-flash" "glm-5.3")
              :key-env "YEAH_ACP_ACCOUNT_ZAI_2_KEY")
        (list :id "hollow" :kind 'openai :host "hollow.example"
              :endpoint "/api/chat"
              :models (list "m-1")
              :key-env "YEAH_ACP_ACCOUNT_HOLLOW_KEY")
        (list :id "local" :auth :none :kind 'openai :host "127.0.0.1"
              :endpoint "/v1/chat/completions"
              :models (list "m-local"))))

(defun yeah-accounts-inner--scenario-full (dir)
  (when (locate-library "gptel")
    (yeah-accounts-inner--fail "gptel is on the load path of the clean Emacs"))
  (yeah-accounts-register-provider
   (lambda (spec key) (list 'fake (plist-get spec :id) key))
   (lambda (_backend _spec model) (list 'probed model)))
  (let* ((specs (yeah-accounts-inner--sample-specs))
         (files (yeah-accounts-write
                 specs
                 (list (cons "YEAH_ACP_ACCOUNT_ZAI_2_KEY" "kk-secret-value"))
                 dir))
         (accounts (car files))
         (keys-file (cadr files)))
    (yeah-accounts-inner--check "keys mode" (file-modes keys-file) #o600)
    (let ((text (with-temp-buffer
                  (insert-file-contents accounts)
                  (buffer-string))))
      (when (string-match-p "kk-secret-value" text)
        (yeah-accounts-inner--fail "the generated code carries the secret"))
      (when (string-match-p "gptel" text)
        (yeah-accounts-inner--fail "the generated code names gptel")))
    ;; The generated file loads and installs the keyed account and the
    ;; explicit local account; the keyed account without a key is skipped.
    (let ((yeah-model-backends nil))
      (load accounts nil t)
      (yeah-accounts-inner--check
       "route count" (length yeah-model-backends) 3)
      (yeah-accounts-inner--check
       "first route" (plist-get (car yeah-model-backends) :name)
       "zai_2/glm-5.3-flash")
      (let ((local (cl-find "local/m-local" yeah-model-backends
                            :key (lambda (route) (plist-get route :name))
                            :test #'equal)))
        (unless local
          (yeah-accounts-inner--fail "the explicit local account built no route"))
        (when local
          (yeah-accounts-inner--check
           "local backend key" (nth 2 (plist-get local :backend)) nil)))
      (dolist (route yeah-model-backends)
        (when (string-prefix-p "hollow/" (plist-get route :name))
          (yeah-accounts-inner--fail "the keyless account built a route"))))))

(defun yeah-accounts-inner--scenario-keyless (_dir)
  (yeah-accounts-register-provider
   (lambda (spec key) (list 'fake (plist-get spec :id) key))
   (lambda (_backend _spec _model) 'probed))
  (let* ((specs (yeah-accounts-inner--sample-specs))
         ;; The hollow key is present but empty: an empty value means
         ;; the absence of the key.
         (routes (yeah-accounts-build
                  specs
                  (list (cons "YEAH_ACP_ACCOUNT_ZAI_2_KEY" "kk")
                        (cons "YEAH_ACP_ACCOUNT_HOLLOW_KEY" "")))))
    (yeah-accounts-inner--check "route count" (length routes) 3)
    (unless (cl-find "local/m-local" routes
                     :key (lambda (route) (plist-get route :name))
                     :test #'equal)
      (yeah-accounts-inner--fail "the explicit local account built no route"))
    (dolist (route routes)
      (when (string-prefix-p "hollow/" (plist-get route :name))
        (yeah-accounts-inner--fail
         "a keyless account with an empty key built a route")))
    ;; A gone keys file holds no keys: the keyed accounts are skipped,
    ;; while the explicit local account still builds its one route.
    (yeah-accounts-inner--check
     "gone-file route count"
     (length (yeah-accounts-build specs nil))
     1)
    (condition-case nil
        (progn
          (yeah-accounts-build
           (list (list :id "bad-auth" :auth :sometimes :kind 'openai
                       :host "h" :endpoint "/e" :models (list "m")))
           nil)
          (yeah-accounts-inner--fail "an unknown :auth built a route"))
      (user-error nil))))

(let ((scenario (getenv "YEAH_ACCOUNTS_SCENARIO"))
      (dir (getenv "YEAH_ACCOUNTS_DIR")))
  (cond ((string-equal scenario "full")
         (yeah-accounts-inner--scenario-full dir))
        ((string-equal scenario "keyless")
         (yeah-accounts-inner--scenario-keyless dir))
        (t
         (message "FAIL unknown scenario %S" scenario)
         (kill-emacs 2)))
  (when yeah-accounts-inner--failures
    (kill-emacs 1))
  (message "PASS %s" scenario)
  (kill-emacs 0))

;;; yeah-accounts-inner.el ends here
