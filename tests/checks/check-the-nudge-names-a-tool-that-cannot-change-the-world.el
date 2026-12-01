;;; check-the-nudge-names-a-tool-that-cannot-change-the-world.el --- the nudge and the world -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The narration nudge names the call the model should make next: it names
;; the tool of the registry that the run has not called yet and that takes
;; a path, because that is the cheapest safe way to touch the project for
;; real.  The tool it named on 2026-12-01 was the tool of the edit -- the
;; run of a task of reading had already read every file it wanted to read,
;; and the next tool of the registry that takes a path was the one that
;; writes.  The model spent eight minutes on the defect it had found and
;; edited the repository of the person.
;;
;; The nudge is advice, and advice that writes is a write.  The nudge names
;; only a tool that cannot change the world: a tool of the kind read, of the
;; kind search or of the kind fetch.
;;
;; Two things are checked here.
;;
;; 1. When the registry of the run holds a tool that writes and a tool that
;;    reads, the nudge names the tool that reads and does not name the tool
;;    that writes.
;; 2. When the registry of the run holds a tool that writes and nothing else,
;;    the nudge names no tool at all.
;;
;; The control of the claim widens the kinds that the nudge may name: the
;; tool that writes is named, and the check then fails by its own
;; assertion.
;;
;; The model here is a FAKE: a transport that answers with a plan.  No
;; network is touched and no model is called.
;;
;; Exit codes: 0 -- the nudge names a tool that cannot change the world;
;; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defun yeah-check--tool (name kind)
  "Return the specification of the tool NAME of the kind KIND.
The tool takes a path, so that the nudge may name it."
  (list :name name :description (format "the tool %s" name)
        :input (list (list :name "path" :type 'string))
        :kind kind :risk "read"
        :handler (lambda (&rest _args) (format "the tool %s ran" name))))

(defun yeah-check--registry (specs)
  "Return the registry snapshot of a run that holds SPECS and nothing else."
  (let ((table (make-hash-table :test #'equal))
        (order nil))
    (dolist (spec specs)
      (puthash (plist-get spec :name) spec table)
      (push (plist-get spec :name) order))
    (cons table (vector (nreverse order)))))

(defun yeah-check--nudge-of (specs)
  "Return the nudge that the run of a model that only plans writes.
The registry of the run holds SPECS, and the model answers the first
request of the run with a plan and nothing else."
  (yeah-perm-rules-reset-for-test)
  (dolist (spec specs)
    (yeah-perm-rules-add (yeah-perm-rule-make (plist-get spec :name) "*" 'allow)))
  (let* ((root (make-temp-file "yeah-nudge-world" t))
         (session (yeah-session-open "nudge-world" root))
         (nudges nil))
    (unwind-protect
        (progn
          (yeah-turn-run session "start"
                         (lambda (_prompt callback)
                           (funcall callback "Let me look at the project first."))
                         nil 60000 1
                         nil nil nil nil (yeah-check--registry specs))
          (dolist (record (yeah-session-records session))
            (when (equal "nudge" (plist-get record :type))
              (push (plist-get record :payload) nudges)))
          (car (nreverse nudges)))
      (ignore-errors (delete-directory root t t)))))

(let ((failures nil)
      (writer (yeah-check--tool "write-it" "edit"))
      (reader (yeah-check--tool "look-it" "read")))
  (let ((nudge (yeah-check--nudge-of (list writer reader))))
    (unless nudge
      (push "the run of a model that only plans wrote no nudge" failures))
    (when (and nudge (string-match-p "write-it" nudge))
      (push (format "the nudge names the tool that writes: %s" nudge) failures))
    (when (and nudge (not (string-match-p "look-it" nudge)))
      (push (format "the nudge does not name the tool that reads: %s" nudge)
            failures)))
  (let ((nudge (yeah-check--nudge-of (list writer))))
    (unless nudge
      (push "the run of a model that only plans wrote no nudge" failures))
    (when (and nudge (string-match-p "Make this call now" nudge))
      (push (format "the nudge names a tool where none may be named: %s" nudge)
            failures)))
  (dolist (failure failures)
    (message "nudge: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-nudge-names-a-tool-that-cannot-change-the-world.el ends here
