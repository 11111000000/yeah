;;; check-the-chat-view-never-shows-a-raw-plist.el -*- lexical-binding: t; no-byte-compile: t -*-

;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The chat view of a session is a conversation, not a dump of the
;; journal.  This check measures that:
;;
;;   1. the bookkeeping of a run (input-queued, input-taken, turn-start,
;;      turn-end, usage-summary, todo) renders as quiet lines that name
;;      the event in words;
;;   2. a record the projection cannot interpret still shows up, and
;;      also only in words;
;;   3. no rendered block contains a raw printed record -- no "(:type",
;;      no payload of an unknown event;
;;   4. `yeah-journal-bookkeeping' = hide moves the machinery out of the
;;      chat view, and the journal view (`v') brings it back.
;;
;; The control: the subject is the default branch of the renderer and the
;; bookkeeping kinds of the projection.  A change that prints a record
;; again (%S of :record) or drops a kind back into the generic dump makes
;; "(:type" or the mystery payload appear in the buffer, and the
;; assertion in (3) fails for a real, visible reason.
;;
;; Exit codes: 0 -- the chat view speaks in words; 1 -- a raw record
;; leaked into it.

;;; Code:

(require 'cl-lib)
(require 'yeah-journal)
(require 'yeah-ui)

(defun check-chat-view--driver ()
  "Return a journal driver with no behaviour."
  (list :ask (lambda (_text _context _callback) t)
        :steer (lambda (_text _context _callback) t)
        :cancel (lambda (_callback) t)
        :capabilities '(:ask :steer :cancel)))

(defun check-chat-view--records ()
  "Return journal records with machinery, one exchange and an unknown event."
  (list (list :type "header" :id 0 :session_id "check" :project "/tmp/check"
              :placement "attached" :profile "build" :model "m")
        (list :type "input-queued" :id 1)
        (list :type "input-taken" :id 2)
        (list :type "turn-start" :id 3)
        (list :type "user-message" :id 4 :payload "hello")
        (list :type "tool-request" :id 5 :tool "read" :args "(\"/tmp/x\")"
              :tool_call_id "call-1")
        (list :type "permission-request" :id 6 :action "read"
              :resource "/tmp/x" :tool_call_id "call-1")
        (list :type "permission-decision" :id 7 :action "read"
              :resource "/tmp/x" :effect "allow" :tool_call_id "call-1")
        (list :type "tool-end" :id 8 :tool "read" :ok t :payload "ok"
              :tool_call_id "call-1")
        (list :type "assistant-message" :id 9 :payload "done")
        (list :type "turn-end" :id 10 :state "completed")
        (list :type "usage-summary" :id 11 :input 42 :output 7 :model "m")
        (list :type "todo" :id 12 :items
              (list (list :text "read" :status "done")))
        (list :type "frobnicate" :id 13 :mystery (list :deep (list :data)))))

(let* ((journal (yeah-journal-open (check-chat-view--driver)
                                    (yeah-ui-view (check-chat-view--records))
                                    "*check chat view*"))
       (failures nil))
  (unwind-protect
      (with-current-buffer (yeah-journal-buffer journal)
        (let ((text (buffer-string)))
          ;; (1) the machinery names itself in words
          (dolist (line '("· prompt queued" "· prompt taken"
                          "· turn started" "· turn completed"
                          "· 42 in / 7 out total · m" "· todo: 1 of 1 done"))
            (unless (string-match-p (regexp-quote line) text)
              (push (format "the chat view does not name %S" line) failures)))
          ;; (2) the unknown event shows up, in words
          (unless (string-match-p "[fF]robnicate event" text)
            (push "the unknown event is invisible" failures))
          ;; (3) no raw record anywhere in the buffer
          (when (string-match-p "(:type" text)
            (push "a raw record (:type ... leaked into the buffer" failures))
          (when (string-match-p "mystery" text)
            (push "the payload of an unknown event leaked into the buffer"
                  failures))
          ;; the conversation is still the conversation
          (unless (and (string-match-p "\\* User" text)
                       (string-match-p "\\* Yeah" text)
                       (string-match-p "\\* Approval" text))
            (push "the conversation blocks are gone from the chat view"
                  failures)))
        ;; (4) hide moves the machinery out, `v' brings it back
        (let ((yeah-journal-bookkeeping 'hide))
          (yeah-journal-full-render journal)
          (when (string-match-p "· prompt queued" (buffer-string))
            (push "hide still shows the bookkeeping in the chat view" failures))
          (unless (string-match-p "\\* Yeah" (buffer-string))
            (push "hide threw the conversation away too" failures)))
        (yeah-journal-toggle-view)
        (unless (eq yeah-journal--view-level 'journal)
          (push "v did not switch to the journal view" failures))
        (unless (string-match-p "· prompt queued" (buffer-string))
          (push "the journal view lost the bookkeeping" failures))
        (when (string-match-p "(:type" (buffer-string))
          (push "the journal view renders a raw record" failures)))
    (yeah-journal-close journal))
  (dolist (failure failures)
    (message "chat view: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-chat-view-never-shows-a-raw-plist.el ends here
