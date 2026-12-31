;;; test-yeah-acp-wire-errors.el --- the wire names its failures -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The handler of 2026-12-31 answered every dispatch failure with a
;; parse error that carried no id: the client could not attach the
;; answer to its request and hung.  The control is a session/new whose
;; session root signals the same file-error the dead service hit: the
;; answer must carry the request's id and the real failure, and a line
;; that truly does not parse must stay a parse error.

;;; Code:

(require 'ert)
(require 'yeah-acp)

(defun test-yeah-acp-wire-errors--parse (response)
  "Parse the RESPONSE line of the wire into a plist."
  (json-parse-string response :object-type 'plist))

(ert-deftest test-yeah-acp-wire-errors/dispatch-failure-carries-the-request-id ()
  "A dispatch error answers -32603 with the request's id and the cause."
  (cl-letf (((symbol-function 'yeah-product-session-root)
             (lambda (&optional _)
               (signal 'file-error
                       (list "Creating directory"
                             "Read-only file system"
                             "/nix/store/orthogonal/projects")))))
    (let* ((response (yeah-acp-handle-message
                      (concat "{\"jsonrpc\":\"2.0\",\"id\":7,"
                              "\"method\":\"session/new\","
                              "\"params\":{\"cwd\":\"/home/az/Projects/yeah\","
                              "\"mcpServers\":null}}")))
             (parsed (test-yeah-acp-wire-errors--parse response)))
      (should (equal (plist-get parsed :id) 7))
      (should (equal (plist-get (plist-get parsed :error) :code) -32603))
      (should (equal (plist-get (plist-get parsed :error) :message)
                     "Creating directory: Read-only file system, /nix/store/orthogonal/projects")))))

(ert-deftest test-yeah-acp-wire-errors/domain-refusal-carries-the-request-id ()
  "A domain refusal keeps -32602 and the id it had."
  (let* ((response (yeah-acp-handle-message
                    (concat "{\"jsonrpc\":\"2.0\",\"id\":3,"
                            "\"method\":\"session/prompt\","
                            "\"params\":{\"sessionId\":\"ghost\","
                            "\"prompt\":[{\"type\":\"text\",\"text\":\"hi\"}]}}")))
           (parsed (test-yeah-acp-wire-errors--parse response)))
    (should (equal (plist-get parsed :id) 3))
    (should (equal (plist-get (plist-get parsed :error) :code) -32602))))

(ert-deftest test-yeah-acp-wire-errors/unparseable-line-is-a-parse-error ()
  "A line the parser cannot read stays -32700 with no id."
  (let* ((response (yeah-acp-handle-message "this is not json"))
         (parsed (test-yeah-acp-wire-errors--parse response)))
    (should (eq (plist-get parsed :id) :null))
    (should (equal (plist-get (plist-get parsed :error) :code) -32700))))

(provide 'test-yeah-acp-wire-errors)
;;; test-yeah-acp-wire-errors.el ends here
