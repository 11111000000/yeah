;;; test-yeah-mcp-tool-timeout.el --- a call of an MCP tool is bounded -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:

;; The scheduler closes an asynchronous call at the timeout the tool
;; declares.  The tools of the MCP servers declared none, so a server
;; that never answered held the run of the session until the run died
;; of its deadline -- the fate of the live session of 2026-12-07.
;; These tests hold the declaration and the close.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-mcp-client)
(require 'yeah-scheduler)

(ert-deftest yeah-mcp-tool-spec-declares-a-timeout ()
  "Every imported tool declares a positive timeout, so the scheduler
has a bound to apply."
  (let* ((client (yeah-mcp-client--make
                  :name "srv"
                  :pending (make-hash-table :test #'equal)
                  :counter 0))
         (tool (list :name "list_agents"
                     :description "List the agents."
                     :inputSchema (list :type "object"
                                        :properties (list :statuses
                                                          (list :type "array")))))
         (spec (yeah-mcp-client-tool-spec client tool)))
    (should (integerp (plist-get spec :timeout)))
    (should (> (plist-get spec :timeout) 0))))

(ert-deftest yeah-mcp-tool-call-that-never-answers-ends-at-its-timeout ()
  "An asynchronous call whose handler never settles is closed by the
scheduler at the bound the tool declares, with a failure that names the
limit."
  (let* ((results nil)
         (call (list :name "tmp-never-answers"
                     :handler (lambda (_args _done)
                                ;; The answer never comes: the timer is
                                ;; the only way this call ends.
                                nil)
                     :args nil
                     :async t
                     :timeout 1)))
    (yeah-scheduler-run (list call)
                        (lambda (batch-results)
                          (setq results batch-results)))
    (let ((deadline (+ (float-time) 3)))
      (while (and (null results) (< (float-time) deadline))
        (accept-process-output nil 0.05)))
    (should results)
    ;; The continuation receives the results of the batch as a vector
    ;; in call order; the batch of this test holds one call.
    (let ((settled (elt results 0)))
      (should (and (consp settled) (plist-get settled :yeah-error)))
      (should (string-match-p "exceeded its timeout"
                              (plist-get settled :yeah-error))))))

(provide 'test-yeah-mcp-tool-timeout)
;;; test-yeah-mcp-tool-timeout.el ends here
