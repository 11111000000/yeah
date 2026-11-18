;;; check-two-children-run-in-one-turn-of-the-parent.el --- two children run in one turn of the parent -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The defect: the audit of wave 35 proved that several children in one turn of
;; the parent work already, and the plan that said otherwise was wrong -- but
;; nothing proved it.  A model that asks for two children in one turn must get
;; two children, both alive, and the turn of the parent must go on.
;;
;; The check runs a real turn of Yeah with a fake model: the model asks for two
;; delegations in one batch, and the children are real children -- they run in
;; sessions of their own, in the same Emacs, with the model of their preset.
;; The transport of a child never answers, so both children are alive when the
;; turn of the parent ends.
;;
;; The verdict is decided by construction: the control of the claim refuses the
;; second delegation, and the check then fails by its own assertion -- the
;; parent has one child, not two.
;;
;; Exit codes: 0 -- two children ran in one turn of the parent; 1 -- they did
;; not.

;;; Code:

(require 'cl-lib)
(require 'yeah-agent)
(require 'yeah-delegate)
(require 'yeah-model)
(require 'yeah-session)
(require 'yeah-turn)

;; The model of the run in force is a special variable of the kernel; a file
;; with lexical binding has to declare it to bind it for everybody else.
(defvar yeah-model--current)

(defvar yeah-check--failures nil
  "The failures this check found.")

(defun yeah-check--preset (directory)
  "Write the preset of the child into DIRECTORY."
  (with-temp-buffer
    (insert "---\nname: reviewer\ndescription: Reviews a diff.\n"
            "model: wave44-child-model\ntools: read\n---\n\n"
            "You are a reviewer.\n")
    (write-region (point-min) (point-max)
                  (expand-file-name "reviewer.md" directory) nil 'silent))
  directory)

(defun yeah-check--parent-transport (state)
  "Return the transport of the parent run.
STATE is a table: the key `asked' counts the calls of the transport, the key
`answers' counts the answers of the model, and the key `callback' holds the
continuation of the transport.  The model asks for two delegations in one
batch, and the continuation of the first of them delivers the next answer of
the model: the turn of the parent goes on after the children have started."
  (lambda (_prompt callback)
    (puthash 'callback callback state)
    (cl-incf (gethash 'asked state))
    (funcall callback
             (list 'tool-call
                   (list (list :name "delegate")
                         (list "reviewer" "look at the first file")
                         (lambda (_value)
                           (cl-incf (gethash 'answers state))
                           (funcall (gethash 'callback state)
                                    "the parent is done")))
                   (list (list :name "delegate")
                         (list "reviewer" "look at the second file")
                         (lambda (_value) nil))))))

(defun yeah-check--spawns (session)
  "Return the records of the spawn of the children of SESSION."
  (cl-remove-if-not (lambda (record)
                      (equal (plist-get record :type) "spawn"))
                    (yeah-session-records session)))

(let* ((directory (make-temp-file "yeah-wave44" t))
       (session (yeah-session-open "parent" directory))
       (state (make-hash-table :test 'equal))
       (yeah-agent-directories (list directory)))
  (puthash 'asked 0 state)
  (puthash 'models nil state)
  (unwind-protect
      (progn
        (yeah-check--preset directory)
        (let ((yeah-delegate--transport-factory
               (lambda (model _system _tools)
                 (push model (gethash 'models state))
                 ;; The child never answers: it is alive when the turn of the
                 ;; parent ends.
                 (lambda (_prompt _callback) nil))))
          (let ((yeah-model--current "wave44-parent-model"))
            (yeah-turn-run session "delegate two reviews"
                           (yeah-check--parent-transport state)
                           (lambda (_request)
                             (list :effect :allow :reply :once)))))
        ;; 1. the parent has two children
        (let ((children (yeah-delegate--children-of session)))
          (unless (= 2 (length children))
            (push (format "the parent delegated %d children, and the claim says two: %S"
                          (length children)
                          (mapcar (lambda (child) (plist-get child :short-id))
                                  children))
                  yeah-check--failures)))
        ;; 2. both children are alive
        (dolist (child (yeah-delegate--children-of session))
          (unless (eq 'running (plist-get child :status))
            (push (format "the child %s ended in %S, and the claim says it is alive"
                          (plist-get child :short-id) (plist-get child :status))
                  yeah-check--failures)))
        ;; 3. the turn of the parent went on
        (unless (> (gethash 'asked state) 1)
          (push (format "the parent was asked %d times, and the claim says the turn of the parent went on"
                        (gethash 'asked state))
                yeah-check--failures))
        ;; 4. the journal of the parent holds both children
        (let* ((spawns (yeah-check--spawns session))
               (ids (sort (mapcar (lambda (record) (plist-get record :short-id))
                                  spawns)
                          #'string<)))
          (unless (= 2 (length spawns))
            (push (format "the journal of the parent holds %d spawns, and the claim says two"
                          (length spawns))
                  yeah-check--failures))
          (unless (equal '("sub-1" "sub-2") ids)
            (push (format "the journal of the parent holds the children %S, and the claim says sub-1 and sub-2"
                          ids)
                  yeah-check--failures)))))
    (yeah-delegate-reset-for-test)
    (ignore-errors (delete-directory directory t)))
  (dolist (failure yeah-check--failures)
    (message "wave44-children: %s" failure))
  (if yeah-check--failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-two-children-run-in-one-turn-of-the-parent.el ends here
