;;; check-the-plugin-contracts-page.el --- the contracts page holds the keys -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The live session of 2026-12-17 spent ~65% of its tokens grepping
;; `node_modules/@getpaseo` to re-derive the contracts of the plugin
;; SDK.  The distillation lives in plugin/yeah-provider/CONTRACTS.md,
;; and this check holds the page to the keys a reader needs: the
;; provider entry, the launch environment, the lifecycle hooks, the
;; provider options on the wire, and the tests.

;; Control: the sed that drops the lifecycle section turns this check
;; red.
;;   sed -i '/The lifecycle hooks/,/^$/d' plugin/yeah-provider/CONTRACTS.md

;;; Code:

(let ((path "plugin/yeah-provider/CONTRACTS.md")
      (failures nil)
      (text nil))
  (unless (file-readable-p path)
    (kill-emacs 1))
  (with-temp-buffer
    (insert-file-contents path)
    (setq text (buffer-string)))
  (dolist (key '("runAcpProvider" "YEAH_ACP_CLIENT_ID"
                 "agent.open.before" "_paseo.providerOptions"
                 "accountEnvName" "npm test" "npx tsc --noEmit"))
    (unless (string-match-p (regexp-quote key) text)
      (push (format "the page does not name %S" key) failures)))
  (dolist (failure failures)
    (message "contracts-page: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-plugin-contracts-page.el ends here
