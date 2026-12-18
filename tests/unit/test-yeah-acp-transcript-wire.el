;;; test-yeah-acp-transcript-wire.el --- permission/usage on the wire; dedup -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The walk of 2026-12-18 found the wire mute about what ran without a
;; question and about what the run cost, and found the settled answer
;; printed on top of the stream that already carried it -- the
;; transcript read the model three times where it spoke once.  The tests
;; pin the road: permission-auto and usage-summary journal events become
;; updates for the client that understands the extended vocabulary, and
;; the settled message never repeats the words the stream carried.

;;; Code:

(require 'ert)
(require 'yeah-acp)
(require 'yeah-turn)

(ert-deftest yeah-acp-permission-auto-becomes-an-update-for-the-vocabulary ()
  "A permission-auto record becomes a permission_auto update for the
client that understands the extended vocabulary, and no update at all
for a client that does not."
  (let ((update (yeah-acp--update-for
                 "permission-auto"
                 (list :action "read" :resource "notes.txt" :effect "allow")
                 7 nil t)))
    (should (equal (plist-get update :sessionUpdate) "permission_auto"))
    (should (equal (plist-get update :action) "read"))
    (should (equal (plist-get update :resource) "notes.txt"))
    (should (equal (plist-get update :effect) "allow")))
  (should (null (yeah-acp--update-for
                 "permission-auto"
                 (list :action "read" :resource "notes.txt" :effect "allow")
                 7 nil nil))))

(ert-deftest yeah-acp-usage-summary-becomes-an-update-for-the-vocabulary ()
  "A usage-summary record becomes a usage update that carries the
numbers and the model, for the client that understands the extended
vocabulary."
  (let ((update (yeah-acp--update-for
                 "usage-summary"
                 (list :input 1696 :output 500 :model "glm-5.3-flash")
                 9 nil t)))
    (should (equal (plist-get update :sessionUpdate) "usage"))
    (should (= (plist-get update :input) 1696))
    (should (= (plist-get update :output) 500))
    (should (equal (plist-get update :model) "glm-5.3-flash")))
  (should (null (yeah-acp--update-for
                 "usage-summary"
                 (list :input 1696 :output 500 :model "glm-5.3-flash")
                 9 nil nil))))

(ert-deftest yeah-acp-assistant-update-never-repeats-the-streamed-words ()
  "An answer the stream carried whole repeats nothing; an answer the
stream carried partly travels as its suffix; an answer the stream
never touched travels whole."
  (let ((full "done -- stopped after notes.txt as asked."))
    ;; the stream carried the whole answer, and the answer is
    ;; substantive: the settled record repeats nothing
    (should (null (yeah-acp--assistant-message-update full full)))
    ;; the stream carried a prefix: the record carries the suffix
    (let ((update (yeah-acp--assistant-message-update full "done")))
      (should (equal (plist-get update :sessionUpdate)
                     "agent_message_chunk"))
      (should (equal (plist-get (plist-get update :content) :text)
                     " -- stopped after notes.txt as asked.")))
    ;; the stream carried nothing: the record travels whole
    (let ((update (yeah-acp--assistant-message-update full nil)))
      (should (equal (plist-get (plist-get update :content) :text) full)))
    ;; a short answer the stream held back travels with the record even
    ;; when the stream and the record name the same words (wave i83)
    (should (yeah-acp--assistant-message-update "done" "done"))))

(provide 'test-yeah-acp-transcript-wire)
;;; test-yeah-acp-transcript-wire.el ends here
