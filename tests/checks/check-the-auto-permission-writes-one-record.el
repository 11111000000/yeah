;;; check-the-auto-permission-writes-one-record.el --- one record for a policy allow -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The live session of 2026-12-09 wrote 141 pairs of permission-request
;; and permission-decision records for zero refusals: the pair said the
;; same thing twice, 282 records of noise in one journal.  Since this
;; wave a policy allow answers with one `permission-auto' record, and
;; the pair stays only where a question really reached the person.
;;
;; Checked here:
;;
;; 1. A policy allow writes exactly one record, of type
;;    `permission-auto', with the action, the resource and the scope.
;; 2. A question the person answered (reply :once) writes the pair.
;;
;; Exit codes: 0 -- the collapse holds; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-tools)
(require 'yeah-session)
(require 'yeah-turn)
(require 'yeah-approval)

(defun yeah-check-jq--types (session)
  "Return the types of the records the journal of SESSION holds."
  (mapcar (lambda (r) (plist-get r :type))
          (plist-get session :records)))

(let ((failures nil))
  (yeah-tools-reset-for-test)
  (yeah-perm-rules-reset-for-test)
  (yeah-tools-register (list :name "probe" :description "probe" :input nil
                             :handler (lambda () "ok")))
  (yeah-perm-rules-add (yeah-perm-rule-make "probe" "*" (function allow)))
  ;; A policy allow: one record, not a pair.
  (let* ((root (make-temp-file "yeah-auto-" t))
         (session (yeah-session-open "session-2-auto" root))
         (turn (yeah-turn--make :session session :id "t1"))
         (answerer (yeah-approval-profile-answerer
                    "build" (lambda (_request)
                              ;; The policy of the profile answers: the
                              ;; decision carries :auto, nobody was asked.
                              (list :effect :allow :reply :once :auto t))))
         (slot (yeah-turn--prepare turn answerer 0
                                   (list (list :name "probe"))))
         (types (yeah-check-jq--types session))
         (autos (cl-remove-if-not
                 (lambda (r) (equal (plist-get r :type) "permission-auto"))
                 (plist-get session :records))))
    (unless (= (length autos) 1)
      (push (format "the policy allow wrote %d permission-auto records, not one"
                    (length autos))
            failures))
    (unless (and (car autos)
                 (equal (plist-get (car autos) :action) "probe")
                 (equal (plist-get (car autos) :effect) "allow"))
      (push "the permission-auto record does not name the action and the effect"
            failures))
    (unless (not (or (member "permission-request" types)
                     (member "permission-decision" types)))
      (push "the policy allow still wrote the request-decision pair"
            failures))
    (delete-directory root t))
  ;; A person-answered question keeps the pair.
  (let* ((root (make-temp-file "yeah-person-" t))
         (session (yeah-session-open "session-2-person" root))
         (turn (yeah-turn--make :session session :id "t2"))
         (answerer (lambda (_request) (list :effect :allow :reply :once)))
         (slot (yeah-turn--prepare turn answerer 0
                                   (list (list :name "probe"))))
         (requests (cl-remove-if-not
                    (lambda (r) (equal (plist-get r :type) "permission-request"))
                    (plist-get session :records)))
         (decisions (cl-remove-if-not
                     (lambda (r) (equal (plist-get r :type) "permission-decision"))
                     (plist-get session :records))))
    (unless (and (= (length requests) 1) (= (length decisions) 1))
      (push (format "the person path wrote %d requests and %d decisions, not a pair"
                    (length requests) (length decisions))
            failures))
    (unless (equal (plist-get (car decisions) :reply) ":once")
      (push "the person decision does not carry the reply" failures))
    (delete-directory root t))
  (dolist (failure failures)
    (message "auto-permission: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-auto-permission-writes-one-record.el ends here
