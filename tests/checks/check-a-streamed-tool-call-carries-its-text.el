;;; check-a-streamed-tool-call-carries-its-text.el --- the words before a tool call travel in the info -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The live turn of 2026-12-08 14:19 wrote its whole self-portrait and
;; asked for `finish' in one answer: the words went to the client as the
;; stream wrote them, and the transport of gptel dropped them -- they
;; never reached the run, the run never journaled them, and the restart
;; of the agent in Paseo lost the answer and kept the verdict.
;;
;; A tool-call answer of a streamed request now carries the words in its
;; info as `:yeah-streamed-text', and the chunks are spent with the leg
;; that wrote them: the next leg of the conversation carries its own
;; text or none.
;;
;; Two things are checked here.
;;
;; 1. A tool-call answer carries the words the stream wrote before it.
;; 2. The next leg of the conversation carries no text it did not write.
;;
;; The gptel here is a FAKE: a request that streams two chunks and then
;; asks for a tool, whose continuation asks for another.  No network is
;; touched.
;;
;; Exit codes: 0 -- the text travels and is spent with its leg; 1 -- it
;; is not.

;;; Code:

(require 'cl-lib)
(require 'yeah-gptel)

(let* ((failures nil)
       (chunk-1 "The self-portrait ")
       (chunk-2 "is written.")
       (whole (concat chunk-1 chunk-2))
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
                 (funcall callback chunk-1 nil)
                 (funcall callback chunk-2 nil)
                 (funcall callback
                          (list 'tool-call
                                (list (list :name "finish")
                                      (list "done")
                                      (lambda (_value)
                                        ;; The next leg of the
                                        ;; conversation asks for another
                                        ;; tool and streams nothing.
                                        (funcall callback
                                                 (list 'tool-call
                                                       (list (list :name "probe")
                                                             nil nil))
                                                 nil))))
                          nil))
                 'fake-fsm)))
    (let ((answers nil))
      (yeah-gptel-request
       "know thyself"
       (lambda (answer &optional info)
         (setq answers (append answers (list (cons answer info)))))
       :stream t
       :on-chunk (lambda (_chunk)))
      (let ((deadline (+ (float-time) 2.0)))
        (while (and (< (length answers) 2)
                    (< (float-time) deadline))
          (accept-process-output nil 0.05)))
      ;; The second leg of the conversation only runs when something
      ;; answers the continuation of the first: the kernel runs it, and
      ;; this check stands in for the kernel.
      (when (and (car answers)
                 (consp (car (car answers)))
                 (eq (car (car (car answers))) 'tool-call))
        (let ((call (car (cdr (car (car answers))))))
          (when (functionp (nth 2 call))
            (funcall (nth 2 call) "the probe ran"))))
      (let ((first (car answers))
            (second (cadr answers)))
        (unless (and first
                     (equal whole
                            (plist-get (cdr first) :yeah-streamed-text)))
          (push (format "the tool-call answer does not carry the words of its stream: %S"
                        (and first (plist-get (cdr first) :yeah-streamed-text)))
                failures))
        (unless (and (consp (car first)) (eq (car (car first)) 'tool-call))
          (push "the first answer was not a tool-call" failures))
        (unless second
          (push "the second leg of the conversation never answered" failures))
        (when (and second
                   (plist-get (cdr second) :yeah-streamed-text))
          (push (format "the second leg carried the text of the first: %S"
                        (plist-get (cdr second) :yeah-streamed-text))
                failures)))))
  (dolist (failure failures)
    (message "streamed-tool-call: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-streamed-tool-call-carries-its-text.el ends here
