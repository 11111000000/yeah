;;; test-yeah-configure.el --- the wizard's pure transitions -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The service init the wizard generates must install the provider,
;; load the accounts file and default the model the person named, and
;; it must never hold a key: the key travels in the keys file and the
;; environment, and a file that holds a key is a file that leaks it.
;; The specs read back from the generated accounts file exactly as the
;; wizard wrote them.

;;; Code:

(require 'ert)
(require 'yeah-configure)
(require 'yeah-accounts)

(ert-deftest yeah-configure-init-text-configures-the-road-and-never-the-key ()
  "The generated init installs the provider, loads the accounts and
defaults the model, and carries no key and no literal secret."
  (let ((content (yeah-configure--init-text
                  "/home/x/.config/yeah/keys.env"
                  "/home/x/.config/yeah/accounts.el"
                  "zai/glm-5.3-flash")))
    (should (string-match-p "(require 'yeah-gptel-providers)" content))
    (should (string-match-p "(yeah-gptel-providers-install)" content))
    (should (string-match-p
             "(load \"/home/x/\\.config/yeah/accounts\\.el\" nil t)" content))
    (should (string-match-p "(setq gptel-model 'zai/glm-5\\.3-flash)" content))
    (should (string-match-p "keys\\.env" content))
    (should-not (string-match-p "sk-" content))
    ;; the generated file must read as Elisp
    (with-temp-buffer
      (insert content)
      (goto-char (point-min))
      (should (ignore-errors (forward-sexp) t)))))

(ert-deftest yeah-configure-read-specs-round-trips-the-generated-file ()
  "The specs read back from the generated accounts file as they went in."
  (let* ((dir (make-temp-file "yeah-configure-specs" t))
         (accounts (expand-file-name "accounts.el" dir))
         (specs (list (list :id "zai" :kind 'openai-responses
                            :host "api.z.ai" :endpoint "/api/v1/responses"
                            :models (list "glm-5.3-flash" "glm-5.3")
                            :key-env "YEAH_ACP_ACCOUNT_ZAI_KEY"))))
    (yeah-accounts-write specs nil dir)
    (let ((read-back (yeah-configure--read-specs accounts)))
      (should (equal (length read-back) 1))
      (should (equal (plist-get (car read-back) :id) "zai"))
      (should (equal (plist-get (car read-back) :kind) 'openai-responses))
      (should (equal (plist-get (car read-back) :models)
                     (list "glm-5.3-flash" "glm-5.3"))))
    (should (null (yeah-configure--read-specs
                   (expand-file-name "gone.el" dir))))
    (delete-directory dir t)))

(provide 'test-yeah-configure)
;;; test-yeah-configure.el ends here
