;;; test-yeah-service-ui-journal.el --- the transcript of a reopened service -*- lexical-binding: t; no-byte-compile: t -*-

;; Copyright (C) 2026  Petr Kosov
;;
;; Part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License 2.0.

;;; Commentary:

;; A service that is opened again continues its own transcript: the
;; second `yeah-service' of one name reuses the buffer of the first
;; instead of multiplying journals and windows.  And the service
;; starts clean only when the person named an init file for it --
;; the argument used to travel inverted, and a service without an
;; init file started bare, with no gptel and no model.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-service-ui)

;; The stand of the fake start ends with this condition: `signal'
;; wants a valid error symbol, one with `error-conditions', or the
;; escape runs past every `condition-case'.
(put 'yeah-service-ui--test-done 'error-conditions
     '(yeah-service-ui--test-done error))
(put 'yeah-service-ui--test-done 'error-message
     "yeah-service-ui: the fake start decided")

(defun yeah-test-journal--cleanup (name)
  "Forget the journal of NAME and kill the buffers it created."
  (remhash name yeah-service-ui--journals)
  (dolist (buffer (buffer-list))
    (when (string-match-p
          (regexp-quote (format "*Yeah service: %s" name))
          (buffer-name buffer))
      (ignore-errors (kill-buffer buffer)))))

(ert-deftest yeah-service-ui-reopens-its-own-transcript ()
  "The second open of one service reuses the buffer of the first."
  (unwind-protect
      (progn
        (let ((first (yeah-service-ui--journal-for "reopened")))
          (should (buffer-live-p (yeah-journal-buffer first)))
          (let ((second (yeah-service-ui--journal-for "reopened")))
            (should (eq first second))
            (should (eq (yeah-journal-buffer first)
                        (yeah-journal-buffer second))))
          (kill-buffer (yeah-journal-buffer first))
          (let ((third (yeah-service-ui--journal-for "reopened")))
            (should-not (eq first third))
            (should (buffer-live-p (yeah-journal-buffer third)))
            (should (equal (buffer-name (yeah-journal-buffer third))
                           "*Yeah service: reopened*")))))
    (yeah-test-journal--cleanup "reopened")))

(ert-deftest yeah-service-ui-starts-clean-only-with-an-init-file ()
  "The service inherits the person's init unless an init file is set."
  (let (captured)
    (cl-letf (((symbol-function 'completing-read) (lambda (&rest _) "build"))
              ((symbol-function 'yeah-service-start)
               (lambda (_name &optional _extra _data _home clean _rules)
                 (setq captured clean)
                 (signal 'yeah-service-ui--test-done nil))))
      (let ((yeah-service-init-file "/tmp/yeah-fake-service-init.el"))
        (condition-case nil
            (yeah-service "clean-arg")
          (yeah-service-ui--test-done t))
        (should (eq captured t)))
      (let ((yeah-service-init-file nil))
        (condition-case nil
            (yeah-service "clean-arg")
          (yeah-service-ui--test-done t))
        (should (eq captured nil))))))

;;; test-yeah-service-ui-journal.el ends here
