;;; check-the-silence-bound-names-what-was-delivered.el --- the bound reports the delivered text -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The live turn of 2026-12-08 12:29 streamed its whole answer and never
;; settled: the provider went silent after the text, and the error that
;; reached the run said only that the provider did not answer within 360
;; seconds.  What the provider had written was thrown away with the
;; chunks of the stream, and nobody could continue the answer, because
;; nobody knew there was one.
;;
;; The bound now reports what was delivered: the info of the error
;; carries the character count, the byte count and the text itself, so
;; the run that retries can continue the answer instead of repeating it.
;; Since wave i35 the info also names the model the request ran on: an
;; answer that never settled never reached the callback that names the
;; model, and a journal that cannot name the model of its stalls cannot
;; count them per account.
;;
;; The gptel here is a FAKE: a request that writes two chunks of the
;; answer and then never answers.  No network, no provider, no installed
;; gptel.
;;
;; Exit codes: 0 — the error of the stall names what was delivered;
;; 1 — it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-gptel)

(let* ((failures nil)
       (chunk-1 "The self-portrait is ")
       (chunk-2 "written.  I verified the numbers against the journal.")
       (whole (concat chunk-1 chunk-2)))
  (let ((gptel-version "0.9.9.6")
        (gptel-backend 'global-backend)
        (gptel-model 'global-model)
        (gptel-tools '(global-tool))
        (gptel-use-tools t)
        (gptel-use-context 'system))
    (cl-letf (((symbol-function 'gptel-make-tool)
               (lambda (&rest slots) slots))
              ((symbol-function 'gptel-request)
               (lambda (_prompt &rest keys)
                 (let ((callback (plist-get keys :callback)))
                   (funcall callback chunk-1 nil)
                   (funcall callback chunk-2 nil)
                   ;; The provider goes silent: no terminal answer, and
                   ;; the sentinel t that closes a stream never arrives.
                   nil)
                 'fake-fsm)))
      (let* ((yeah-gptel-request-timeout 0.2)
             (answers nil)
             (chunks nil))
        (yeah-gptel-request
         "know thyself"
         (lambda (answer &optional info)
           (setq answers (append answers (list (cons answer info)))))
         :stream t
         :on-chunk (lambda (chunk)
                     (setq chunks (append chunks (list chunk)))))
        (let ((deadline (+ (float-time) 2.0)))
          (while (and (< (length answers) 1)
                      (< (float-time) deadline))
            (accept-process-output nil 0.05)))
        (let* ((pair (car answers))
               (answer (car pair))
               (info (cdr pair)))
          (unless (and (= (length answers) 1)
                       (consp answer) (eq (car answer) 'error)
                       (string-match-p "did not answer within"
                                       (cdr answer)))
            (push (format "the stall did not end in one error that names the bound: %S"
                          answer)
                  failures))
          (unless (and info
                       (= (length whole)
                          (plist-get info :delivered-chars)))
            (push (format "the error does not name the characters delivered: %S"
                          info)
                  failures))
          (unless (and info
                       (= (string-bytes whole)
                          (plist-get info :delivered-bytes)))
            (push "the error does not name the bytes delivered" failures))
          (unless (and info
                       (equal whole (plist-get info :delivered-text)))
            (push (format "the error does not carry the delivered text: %S"
                          (plist-get info :delivered-text))
                  failures))
          (unless (and info
                       (equal "global-model" (plist-get info :yeah-model)))
            (push (format "the error does not name the model that stalled: %S"
                          (plist-get info :yeah-model))
                  failures))
          (unless (equal chunks (list chunk-1 chunk-2))
            (push (format "the chunks of the stream did not reach on-chunk: %S"
                          chunks)
                  failures))))))
  (dolist (failure failures)
    (message "stall-report: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-silence-bound-names-what-was-delivered.el ends here
