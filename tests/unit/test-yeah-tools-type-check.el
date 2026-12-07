;;; test-yeah-tools-type-check.el --- the unknown type takes any value -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:

;; A parameter whose MCP schema names a type the registry does not know
;; arrives with the type `t'.  The live session of 2026-12-07 burned
;; eight calls on one argument because the check rejected every value
;; of an unknown type.  These tests hold the promise the mapping makes:
;; a type that is not known takes any value.

;;; Code:

(require 'ert)
(require 'yeah-tools)

(ert-deftest yeah-tools-type-check-unknown-type-takes-any-value ()
  "The type `t' accepts a string, a number, a list and nil."
  (should (yeah-tools--type-check "text" 't))
  (should (yeah-tools--type-check 12 't))
  (should (yeah-tools--type-check (list "running" "idle") 't))
  (should (yeah-tools--type-check nil 't)))

(ert-deftest yeah-tools-type-check-known-types-still-bite ()
  "The known types keep their teeth: a wrong value is refused."
  (should-not (yeah-tools--type-check "text" 'integer))
  (should-not (yeah-tools--type-check 12 'string))
  (should-not (yeah-tools--type-check (list "running") 'string)))

(ert-deftest yeah-tools-call-accepts-an-array-of-a-mcp-tool ()
  "A call of a tool whose argument is of the type `t' passes the value
the model sent, the way the live call of `mcp--paseo--list_agents'
could not."
  (yeah-tools-reset-for-test)
  (let* ((received nil)
         (spec (list :name "tmp-mcp-array"
                     :description "A remote tool with an array-typed argument."
                     :input (list (list :name "statuses" :type 't))
                     :handler (lambda (statuses)
                                (setq received statuses)
                                "ok"))))
    (yeah-tools-register spec)
    (should (equal "ok" (yeah-tools-call "tmp-mcp-array"
                                         (list (list "running" "idle")))))
    (should (equal (list "running" "idle") received)))
  (yeah-tools-reset-for-test))

(provide 'test-yeah-tools-type-check)
;;; test-yeah-tools-type-check.el ends here
