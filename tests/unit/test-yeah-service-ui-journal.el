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
;; instead of multiplying journals and windows.

;; The service always starts clean, whatever the init file says, and
;; the check observes the consequence -- the command the service
;; actually runs -- and not the argument a caller passes: a batch
;; Emacs never reads the person's init, so a service without an init
;; file has no gptel and no model, and the buffer of such a service
;; says so, naming the init file as the road to a model.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-service-ui)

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

(ert-deftest yeah-service-ui-starts-clean-and-names-a-missing-model ()
  "The command the service runs carries -Q and --batch whatever the
init file says, and a service without a model says so in its buffer."
  (dolist (init-file (list nil "/tmp/yeah-fake-service-init.el"))
    (let* ((name "clean-note")
           (captured nil)
           (stand (make-process :name "yeah-clean-stand"
                                :command '("cat") :noquery t)))
      (cl-letf (((symbol-function 'completing-read) (lambda (&rest _) "build"))
                ((symbol-function 'make-process)
                 (lambda (&rest args)
                   (setq captured (plist-get args :command))
                   stand))
                ((symbol-function 'yeah-client-connect)
                 (lambda (&rest _)
                   (yeah-client--make
                    :connection stand
                    :pending (make-hash-table :test 'equal))))
                ((symbol-function 'yeah-client-request)
                 (lambda (&rest _) nil))
                ((symbol-function 'pop-to-buffer) (lambda (&rest _) nil)))
        (unwind-protect
            (let ((yeah-service-init-file init-file))
              (yeah-service name)
              ;; The journal renders on a debounce (0.05 s).  Wait for
              ;; the consequence within a bound, not one fixed slice of
              ;; time: `accept-process-output' returns early when any
              ;; process speaks, and under the full suite a neighbour's
              ;; output stole the window (2026-12-29: two full-suite
              ;; reds on an empty buffer, the file alone green).  The
              ;; init-file branch asserts an absence, and the note is
              ;; written only when the init file is nil, so no timing
              ;; can change its verdict.
              (let ((buffer (get-buffer (format "*Yeah service: %s*" name)))
                    (deadline (+ (float-time) 2.0)))
                (should (buffer-live-p buffer))
                (when (null init-file)
                  (while (and (< (float-time) deadline)
                              (with-current-buffer buffer
                                (not (string-match-p "has no model"
                                                     (buffer-string)))))
                    (accept-process-output nil 0.05)))
              ;; the consequence: the command the service runs
              (should (member "-Q" captured))
              (should (member "--batch" captured))
              ;; the surface: a service with no model says so
              (with-current-buffer buffer
                (if init-file
                    (should-not (string-match-p "has no model"
                                                (buffer-string)))
                  (should (string-match-p "has no model" (buffer-string)))
                  (should (string-match-p "yeah-service-init-file"
                                          (buffer-string)))))))
          (yeah-service-stop name)
          (yeah-test-journal--cleanup name))))))

;;; test-yeah-service-ui-journal.el ends here
