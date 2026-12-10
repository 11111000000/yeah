;;; check-a-big-output-answers-with-its-tail.el --- a big output answers with its tail -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The output of a command can be anything: a command that prints a
;; gigabyte holds the one thread the interface has the moment its
;; whole buffer becomes a string.  The same freeze lives in the diff
;; of git -- the sentinel answered with the whole diff buffer -- and
;; the two share one shape.
;;
;; Since wave i61 both answers are cut to the tail: the end of a log
;; and the end of a diff are the parts that answer, and the string the
;; tools hold is bounded by `yeah-process--output-tail'.
;;
;; Two things are checked here.
;;
;; 1. A command that prints past the tail answers with the tail: the
;;    answer is bounded and its end is the end of the output.
;; 2. A command that prints under the tail answers with everything.
;;
;; Exit codes: 0 -- the tail holds; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-process)
(require 'yeah-result)

(defun yeah-check--text-of (value)
  "Return the model text of a bash tool VALUE."
  (or (plist-get value :content)
      (plist-get value :error)
      (format "%S" value)))

(defun yeah-check--wait-for (predicate &optional timeout)
  "Wait until PREDICATE holds, at most TIMEOUT seconds."
  (let ((deadline (+ (float-time) (or timeout 20))))
    (while (and (not (funcall predicate))
                (< (float-time) deadline))
      (accept-process-output nil 0.05))
    (funcall predicate)))

(let ((failures nil))
  ;; The output reader itself is bounded: a job whose buffer holds more
  ;; than the tail answers with the tail, and the tail reaches the end.
  (let* ((buffer (generate-new-buffer " *check-tail*"))
         (job (yeah-process--make-job
               :id "check-tail" :run-id "check" :process nil
               :stderr-process nil :buffer buffer :output nil
               :status "exited" :exit 0 :started (float-time)
               :settled t :answered nil))
         (text nil))
    (with-current-buffer buffer
      (insert (format "head %s\n" (make-string 5000 ?h)))
      (insert (format "%s\nthe end of the output" (make-string 400000 ?e))))
    (setq text (yeah-process--output job))
    (unless (<= (length text) (+ 2 400000 100))
      (push (format "the output reader returned %d characters, past the tail"
                    (length text))
            failures))
    (unless (and (stringp text) (string-match-p "the end of the output" text))
      (push "the tail of the output does not reach the end" failures))
    (when (stringp text)
      (unless (string-match-p (make-string 10 ?e) text)
        (push "the tail of the output lost its last characters" failures)))
    (when (stringp text)
      (when (string-match-p "head hhhh" text)
        (push "the output reader returned the head of a big buffer" failures)))
    (kill-buffer buffer))
  ;; A command under the tail answers with everything.
  (let* ((result nil))
    (yeah-process-bash '("seq 1 50" 10)
                       (lambda (value) (setq result value)))
    (yeah-check--wait-for (lambda () result))
    (let ((text (and result (yeah-check--text-of result))))
      (unless (stringp text)
        (push "the command with a small output was not answered" failures))
      (when (stringp text)
        (unless (string-match-p "1" text)
          (push "the small answer lost its head" failures))
        (unless (string-match-p "50" text)
          (push "the small answer lost its tail" failures)))))
  (dolist (failure failures)
    (message "output-tail: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-big-output-answers-with-its-tail.el ends here
