;;; check-the-auto-approval-settles-its-request.el --- auto allow settles its request -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The phone walk of 2026-12-29 read `awaiting-approval·20' for a session
;; whose every confirmation was given automatically.  The async road
;; (the attached/mobile placement) writes the permission-request before
;; it asks the answerer (wave i116); an immediate auto allow then writes
;; one permission-auto record instead of a decision (wave i50), leaving
;; the request without a decision.  The projection carried that request
;; as a question forever owed, so the mode line counted a waiting run
;; nobody waited on and the chat grew an Approval heading per call.
;;
;; Checked here, through the kernel turn (not a hand-built projection):
;;
;; 1. The async auto path writes request + auto, and the projection
;;    settles it: no pending approval, the approval approved and :auto,
;;    the state running -- not awaiting-approval.
;; 2. The sync auto path still writes exactly one permission-auto record
;;    and no request (the claim of wave i50 holds).
;;
;; The control of the wave removes the projection's auto-settle and the
;; first case reddens by its own assertion (pending 1, awaiting-approval).
;;
;; Exit codes: 0 -- the request is settled; 1 -- it is not.

;;; Code:

(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-tools)
(require 'yeah-session)
(require 'yeah-turn)
(require 'yeah-approval)
(require 'yeah-ui)

(defun yeah-check--types (session)
  "Return the record types the journal of SESSION holds."
  (mapcar (lambda (r) (plist-get r :type)) (plist-get session :records)))

(let ((failures nil))
  (yeah-tools-reset-for-test)
  (yeah-perm-rules-reset-for-test)
  (yeah-tools-register (list :name "probe" :description "probe"
                             :risk "execute" :input nil
                             :handler (lambda () "ok")))
  ;; 1. The async auto path: request + auto, settled by the projection.
  (let* ((root (make-temp-file "yeah-auto-async-" t))
         (session (yeah-session-open "auto-async" root))
         (turn (yeah-turn--make :session session :id "t1"))
         (answerer (yeah-approval-profile-answerer
                    "auto"
                    (yeah-approval-async
                     (lambda (_request done)
                       (funcall done (list :effect :allow :reply :once
                                           :auto t))))))
         (slot (yeah-turn--prepare turn answerer 0
                                   (list (list :name "probe"))))
         (types (yeah-check--types session))
         (view (yeah-ui-view (plist-get session :records)))
         (status (plist-get view :status))
         (approval (cl-find-if (lambda (b) (eq (plist-get b :kind) :approval))
                               (plist-get view :blocks))))
    (unless (and (member "permission-request" types)
                 (member "permission-auto" types))
      (push "the async auto path did not write request + auto" failures))
    (unless (= 0 (plist-get status :pending-approval-count))
      (push (format "the async auto request stayed owed: pending %d"
                    (plist-get status :pending-approval-count))
            failures))
    (when (eq (plist-get status :state) 'awaiting-approval)
      (push "the async auto run reads awaiting-approval" failures))
    (unless (and approval
                 (eq (plist-get approval :state) 'approved)
                 (plist-get approval :auto))
      (push "the async auto approval is not approved and :auto" failures))
    (delete-directory root t))
  ;; 2. The sync auto path: one record, no request (wave i50).
  (let* ((root (make-temp-file "yeah-auto-sync-" t))
         (session (yeah-session-open "auto-sync" root))
         (turn (yeah-turn--make :session session :id "t2"))
         (answerer (yeah-approval-profile-answerer
                    "auto" (lambda (_request)
                             (list :effect :allow :reply :once :auto t))))
         (slot (yeah-turn--prepare turn answerer 0
                                   (list (list :name "probe"))))
         (types (yeah-check--types session)))
    (unless (and (member "permission-auto" types)
                 (not (member "permission-request" types))
                 (not (member "permission-decision" types)))
      (push "the sync auto path no longer writes exactly one record" failures))
    (delete-directory root t))
  (dolist (failure failures)
    (message "auto-approval-settle: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-auto-approval-settles-its-request.el ends here
