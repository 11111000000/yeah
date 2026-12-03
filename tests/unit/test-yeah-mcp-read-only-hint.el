;;; test-yeah-mcp-read-only-hint.el --- a declared look travels as read -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;;
;; A tool of a foreign MCP server that declares `readOnlyHint' in its
;; annotations declares that it only looks, and a declared look travels
;; as the risk `read': the profile `plan' allows it.  A tool that says
;; nothing declares no risk, and a risk that is not known changes the
;; world -- the plan profile denies it.  The live session of 2026-12-03
;; spent its last refusal on a read-only browser call in plan mode.

;;; Code:

(require 'ert)
(require 'yeah-mcp-client)
(require 'yeah-risk)
(require 'yeah-perm)
(require 'yeah-tools)

(ert-deftest yeah-mcp-read-only-hint-declares-the-risk-read ()
  "A tool with the readOnlyHint annotation declares the risk read."
  (let* ((client (yeah-mcp-client--make :name "srv"))
         (spec (yeah-mcp-client-tool-spec
                client
                (list :name "list_tabs"
                      :description "list the tabs"
                      :annotations (list :readOnlyHint t)))))
    (should (equal (yeah-tools-risk (plist-get spec :name)) nil))
    (should (equal (plist-get spec :risk) "read"))))

(ert-deftest yeah-mcp-without-a-hint-declares-nothing ()
  "A tool without the hint declares no risk: unknown changes the world."
  (let* ((client (yeah-mcp-client--make :name "srv"))
         (spec (yeah-mcp-client-tool-spec
                client
                (list :name "write_file" :description "writes"))))
    (should (null (plist-get spec :risk)))))

(ert-deftest yeah-mcp-read-only-tool-is-allowed-in-plan ()
  "A registered read-only MCP tool is allowed by the plan profile."
  (yeah-tools-reset-for-test)
  (yeah-tools-register
   (yeah-mcp-client-tool-spec
    (yeah-mcp-client--make :name "srv")
    (list :name "list_tabs"
          :description "list the tabs"
          :annotations (list :readOnlyHint t))))
  (let ((rules (yeah-perm-profile "plan")))
    (should (eq 'allow (yeah-perm-effect "mcp--srv--list_tabs" "mcp:srv" rules)))))

(provide 'test-yeah-mcp-read-only-hint)
;;; test-yeah-mcp-read-only-hint.el ends here
