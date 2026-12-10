;;; check-the-acp-allow-writes-one-record.el --- one record for an ACP allow -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The claim of wave i47 said a policy allow answers with one
;; `permission-auto' record, and its check proved it -- on a kernel
;; answerer that carried :auto by hand.  The live ACP session of
;; 2026-12-10 (session-2-f0236e) wrote seventy five pairs of
;; permission-request and permission-decision records for allows no
;; question reached, every pair saying "the workspace grant allows this
;; action": the branches of the ACP route -- the mode that allows, the
;; shell grant, the outside grant and the workspace grant -- returned
;; allows without :auto, so the turn journaled the pair.  The claim held
;; for the kernel path and not for the route the live sessions take.
;;
;; Since this wave the ACP branches carry :auto, and one record answers
;; for the pair there too.
;;
;; Checked here, through the real `yeah-acp--session-answerer' (not a
;; hand-made answerer):
;;
;; 1. The mode that allows without a question (plan, a read tool)
;;    writes one `permission-auto' record and no pair.
;; 2. The workspace grant that allows without a question (build, the
;;    wildcard grant of the session rules) writes one
;;    `permission-auto' record and no pair.
;;
;; Exit codes: 0 -- the collapse holds; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-acp)
(require 'yeah-perm)
(require 'yeah-tools)
(require 'yeah-session)
(require 'yeah-turn)

(defun yeah-check-acp--types (session)
  "Return the types of the records the journal of SESSION holds."
  (mapcar (lambda (r) (plist-get r :type))
          (plist-get session :records)))

(defun yeah-check-acp--scenario (name mode)
  "Run one call of the probe tool through the real session answerer.
NAME is the id of the session of the scenario and MODE is the mode of
the state.  The standing rules the answerer reads are the rules of the
process, so a scenario that wants a grant adds it to the rules of the
process first.  Return the records the journal of the session holds
after the call."
  (let* ((root (make-temp-file (format "yeah-acp-auto-%s-" name) t))
         (session (yeah-session-open name root))
         (turn (yeah-turn--make :session session :id (format "%s-turn" name)))
         (state (list :id name :session session :cwd root :mode mode
                      :workspace-trust t))
         (answerer (yeah-acp--session-answerer state)))
    (yeah-turn--prepare turn answerer 0 (list (list :name "probe")))
    (let ((records (plist-get session :records)))
      (ignore-errors (delete-directory root t))
      records)))

(let ((failures nil))
  (yeah-tools-reset-for-test)
  (yeah-perm-rules-reset-for-test)
  ;; The probe declares the kind of a tool of looking: the plan profile
  ;; allows it without a question, and the build profile leaves it to
  ;; the grants.
  (yeah-tools-register
   (list :name "probe" :description "probe" :kind "read" :risk "read"
         :input nil :handler (lambda () "ok")))
  ;; A mode allow: the plan mode allows the read tool, nobody is asked.
  (let* ((records (yeah-check-acp--scenario "check-mode" "plan"))
         (autos (cl-remove-if-not
                 (lambda (r) (equal (plist-get r :type) "permission-auto"))
                 records))
         (types (mapcar (lambda (r) (plist-get r :type)) records)))
    (unless (= (length autos) 1)
      (push (format "the mode allow wrote %d permission-auto records, not one"
                    (length autos))
            failures))
    (unless (and (car autos)
                 (equal (plist-get (car autos) :action) "probe")
                 (equal (plist-get (car autos) :effect) "allow"))
      (push "the permission-auto record of the mode does not name the action and the effect"
            failures))
    (unless (not (or (member "permission-request" types)
                     (member "permission-decision" types)))
      (push "the mode allow still wrote the request-decision pair"
            failures)))
  ;; A workspace grant: the build mode trusts one grant, and the
  ;; wildcard rule of the process answers for the workspace.
  (yeah-perm-rules-add (yeah-perm-rule-make "*" "*" 'allow))
  (let* ((records (yeah-check-acp--scenario "check-grant" "build"))
         (autos (cl-remove-if-not
                 (lambda (r) (equal (plist-get r :type) "permission-auto"))
                 records))
         (types (mapcar (lambda (r) (plist-get r :type)) records)))
    (unless (= (length autos) 1)
      (push (format "the workspace grant wrote %d permission-auto records, not one"
                    (length autos))
            failures))
    (unless (and (car autos)
                 (equal (plist-get (car autos) :action) "probe")
                 (equal (plist-get (car autos) :effect) "allow"))
      (push "the permission-auto record of the grant does not name the action and the effect"
            failures))
    (unless (not (or (member "permission-request" types)
                     (member "permission-decision" types)))
      (push "the workspace grant still wrote the request-decision pair"
            failures)))
  (dolist (failure failures)
    (message "acp-auto-permission: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-acp-allow-writes-one-record.el ends here
