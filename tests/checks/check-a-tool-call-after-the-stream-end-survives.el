;;; check-a-tool-call-after-the-stream-end-survives.el --- the call that follows the end of a stream survives -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The live turn of 2026-12-09 asked "read https://example.com" and hung
;; for four minutes and eight seconds: the provider wrote the call of the
;; `fetch' tool and ended the stream, gptel handed the end of the stream to
;; the callback and moved its machine to the tool state afterwards, and the
;; transport settled the request on the end of the stream -- so the call of
;; the model was dropped, the run saw an empty answer, and the turns of
;; "your last answer was empty" ended the turn with nothing done.
;;
;; The end of a stream waits one tick for the tool calls that follow it.
;;
;; The gptel here is a FAKE that keeps the order of the real one:
;; `gptel-curl--stream-cleanup' calls the callback with the end of the
;; stream and moves the machine of the request to the tool state
;; afterwards, and the tool calls arrive in the callback one tick later.
;; No network is touched.
;;
;; Exit codes: 0 -- the call of the model reached the run and the empty
;; answer of the end of the stream did not; 1 -- it did not.

;;; Code:

(require 'cl-lib)
(require 'yeah-gptel)

(let* ((failures nil)
       (words "I will read the middle of it.")
       (gptel-version "0.9.9.6")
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
                 ;; The stream writes its words.
                 (funcall callback words nil)
                 ;; The stream ends: gptel hands the end of the stream to
                 ;; the callback ...
                 (funcall callback t nil)
                 ;; ... and moves the machine of the request to the tool
                 ;; state afterwards, so the call of the model arrives
                 ;; after the end of the stream.
                 (funcall callback
                          (list 'tool-call
                                (list (list :name "fetch")
                                      (list "https://example.com")
                                      (lambda (_value) nil)))
                          nil)
                 'fake-fsm))))
    (let ((answers nil))
      (yeah-gptel-request
       "read https://example.com"
       (lambda (answer &optional info)
         (setq answers (append answers (list (cons answer info)))))
       :stream t
       :on-chunk (lambda (_chunk)))
      (let ((deadline (+ (float-time) 2.0)))
        (while (and (null answers) (< (float-time) deadline))
          (accept-process-output nil 0.05)))
      (let ((tool-answer (cl-find-if (lambda (answer)
                                       (and (consp (car answer))
                                            (eq (car (car answer)) 'tool-call)))
                                     answers)))
        (unless tool-answer
          (push (format "the call of the model never reached the run: %S"
                        (mapcar #'car answers))
                failures))
        ;; The empty answer of the end of the stream must not have reached
        ;; the run: the model asked for a tool, not for silence.
        (when (member "" (mapcar #'car answers))
          (push "the run settled on the empty answer of the end of the stream"
                failures))
        ;; The words the stream wrote before the call are still there.
        (when (and tool-answer
                   (not (equal words
                               (plist-get (cdr tool-answer) :yeah-streamed-text))))
          (push (format "the words of the stream did not reach the run: %S"
                        (plist-get (cdr tool-answer) :yeah-streamed-text))
                failures)))))
  (dolist (failure failures)
    (message "tool-call-after-stream-end: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-tool-call-after-the-stream-end-survives.el ends here
