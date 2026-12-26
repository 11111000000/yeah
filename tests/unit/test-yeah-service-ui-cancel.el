;;; test-yeah-service-ui-cancel.el --- the cancel of a service screen -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The cancel of a service screen is confirmed by the answer to the
;; prompt of that screen.  With no prompt in flight nothing confirms
;; it, and the status line of the screen stayed on `cancelling' for
;; good -- the walk of the screens found it on 2026-12-26, the first
;; day its service cases could run.  These tests hold the three
;; states of the screen to what the journal says of each.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-service-ui)

(defmacro yeah-cancel-test--screen (busy &rest body)
  "Run BODY in a service screen whose status is BUSY.
`sent' names the notifications that left the screen and `records'
those the screen appended; the journal itself is not touched."
  (declare (indent 1))
  `(with-temp-buffer
     (let ((yeah-service-ui--client 'the-client)
           (yeah-service-ui--session-id "session-1")
           (yeah-service-ui--busy ,busy)
           (yeah-service-ui--event-id 0)
           (sent nil)
           (records nil))
       (cl-letf (((symbol-function 'yeah-client-notify)
                  (lambda (_client method params &rest _)
                    (push (list method params) sent)))
                 ((symbol-function 'yeah-service-ui--append-record)
                  (lambda (record) (push record records)))
                 ((symbol-function 'yeah-service-ui--update-journal)
                  (lambda (&rest _) nil)))
         ,@body))))

(defun yeah-cancel-test--payloads (records)
  "Return the payloads of RECORDS, oldest first."
  (mapcar (lambda (record) (plist-get record :payload)) (nreverse records)))

(ert-deftest yeah-service-ui-cancel-with-nothing-in-flight-stays-idle ()
  "The notification goes out -- a turn may run from another screen --
and the status stays idle: nothing of this screen waits for an
answer, and the journal says so."
  (yeah-cancel-test--screen nil
    (call-interactively #'yeah-service-ui--cancel)
    (should (equal '(("session/cancel" (:sessionId "session-1")))
                   sent))
    (should-not yeah-service-ui--busy)
    (should (equal '("cancel sent; no prompt of this buffer was in flight")
                   (yeah-cancel-test--payloads records)))))

(ert-deftest yeah-service-ui-cancel-with-a-prompt-in-flight-waits ()
  "While the screen answers a prompt the cancel waits for the service:
the status reads `cancelling' until the answer comes."
  (yeah-cancel-test--screen t
    (call-interactively #'yeah-service-ui--cancel)
    (should (eq yeah-service-ui--busy :cancelling))
    (should (equal '("cancel requested; waiting for the service to confirm")
                   (yeah-cancel-test--payloads records)))
    ;; a second cancel sends the notification again and changes nothing
    (call-interactively #'yeah-service-ui--cancel)
    (should (eq yeah-service-ui--busy :cancelling))
    (should (equal '("cancel requested; waiting for the service to confirm"
                     "cancel sent again; still waiting for the service to confirm")
                   (yeah-cancel-test--payloads records)))
    (should (= 2 (length sent)))))

(ert-deftest yeah-service-ui-cancel-without-a-session-refuses ()
  "A screen with no session has nothing to cancel and says so."
  (yeah-cancel-test--screen nil
    (setq yeah-service-ui--session-id nil)
    (should-error (call-interactively #'yeah-service-ui--cancel)
                  :type 'user-error)
    (should-not sent)
    (should-not records)))

(provide 'test-yeah-service-ui-cancel)
;;; test-yeah-service-ui-cancel.el ends here
