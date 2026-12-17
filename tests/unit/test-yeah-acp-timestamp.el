;;; test-yeah-acp-timestamp.el --- the wire carries the wall clock -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The owner decided on 2026-12-17 that session/update carries the wall
;; clock of the update: a client may show when a chunk arrived without
;; asking the journal.  The field is additive -- a client that ignores
;; unknown fields is unaffected -- and every update carries it.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'json)
(require 'yeah-acp)

(ert-deftest yeah-acp-update-carries-the-timestamp ()
  "Every session/update names the moment it left the kernel."
  (let* ((sent nil)
         (yeah-acp--output-function
          (lambda (line) (setq sent line)))
         (update (list :sessionUpdate "agent_message_chunk"
                       :content (list :type "text" :text "the answer"))))
    (yeah-acp--send-update "session-timestamp" update)
    (let* ((object (json-parse-string sent :object-type 'plist))
           (params (plist-get object :params))
           (stamp (plist-get params :timestamp)))
      (should (stringp stamp))
      (should (string-match-p
               "\\`[0-9]\\{4\\}-[0-9]\\{2\\}-[0-9]\\{2\\}T[0-9]\\{2\\}:[0-9]\\{2\\}:[0-9]\\{2\\}Z\\'"
               stamp))
      ;; The known fields of the wire survive the addition.
      (should (equal "session/update" (plist-get object :method)))
      (should (equal "session-timestamp" (plist-get params :sessionId)))
      (should (equal "agent_message_chunk"
                     (plist-get (plist-get params :update) :sessionUpdate))))))

(provide 'test-yeah-acp-timestamp)
;;; test-yeah-acp-timestamp.el ends here
