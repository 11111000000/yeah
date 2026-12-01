;;; check-the-service-path-gives-a-run-a-deadline.el --- the service path gives a run a deadline -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A client that drives Yeah through ACP has nobody beside it: a run that
;; hangs holds the client and the service with it.  The kernel knows the
;; deadline of a run, and the control reads it from the frozen
;; configuration of the input -- and the path of ACP filled that
;; configuration with nothing at all, so that a run that arrived over the
;; wire ran for ever.
;;
;; Two things are checked here.
;;
;; 1. The frozen configuration of a prompt that arrives over ACP names the
;;    deadline of the run.
;; 2. A run that carries that deadline ends when the deadline passes, and
;;    the journal says that the deadline was the reason.
;;
;; The model here is a FAKE: a transport that never answers.  No network is
;; touched.
;;
;; Exit codes: 0 -- the run of the service path has a deadline; 1 -- it has
;; none.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-acp)
(require 'yeah-control)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defun yeah-check--silent-transport ()
  "Return a transport that never answers the model."
  (lambda (_prompt _callback) nil))

(defun yeah-check--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(defun yeah-check--run ()
  "Run a turn over the control with the frozen of the service path.
Return what happened: whether the run ended, and the records of it."
  ;; The deadline of the check is a second: the deadline of the service is
  ;; half an hour, and the check does not wait for it.
  (let ((yeah-acp-default-deadline-seconds 1))
    (let* ((root (make-temp-file "yeah-deadline" t))
           (session (yeah-session-open "deadline" root))
           (frozen (yeah-acp--frozen))
           (control (yeah-control-new session (yeah-check--silent-transport)
                                      nil 60000 2))
           (ended nil))
      (yeah-control-submit control "the task of the run" frozen
                           (lambda (_completion) (setq ended t)))
      (let ((deadline (+ (float-time) 15)))
        (while (and (not ended) (< (float-time) deadline))
          (accept-process-output nil 0.02)))
      (let ((result (list :frozen frozen
                           :ended ended
                           :records (yeah-check--records root "deadline"))))
        (ignore-errors (delete-directory root t t))
        result))))

(defun yeah-check--cancel-payload (records)
  "Return the payload of the record that says the run was cancelled, or nil."
  (let ((record (cl-find-if
                 (lambda (candidate)
                   (equal "cancel" (plist-get candidate :type)))
                 records)))
    (when record
      (format "%s" (or (plist-get record :payload) "")))))

(defun yeah-check--failures (result)
  "Return the ways in which the run of the service path has no deadline."
  (let* ((frozen (plist-get result :frozen))
         (records (plist-get result :records))
         (failures nil))
    (unless (and (listp frozen) (plist-get frozen :deadline-seconds))
      (push (format "the frozen configuration of a prompt of ACP names no deadline: %S" frozen)
            failures))
    (unless (plist-get result :ended)
      (push "the run of the service path did not end: it has no deadline"
            failures))
    (unless (string-match-p "deadline" (or (yeah-check--cancel-payload records) ""))
      (push "the journal does not say that the deadline was the reason of the end"
            failures))
    failures))

(let ((failures (yeah-check--failures (yeah-check--run))))
  (dolist (failure failures)
    (message "deadline: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-service-path-gives-a-run-a-deadline.el ends here
