;;; check-an-empty-queue-leaves-no-file.el --- an empty queue leaves no file behind -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The queue of the pending inputs of a session is a file on the disk, and
;; the file stayed behind when the queue emptied: the directory of the
;; queues held thirty-three thousand files on 2026-12-01, and a missing
;; file is an empty queue, so every one of them said nothing.
;;
;; Two things are checked here.
;;
;; 1. The file of a session is gone when its queue empties.
;; 2. A queue that empties and fills again leaves no pile behind: the
;;    directory of the queues does not grow with the sessions that came and
;;    went.
;;
;; No network is touched and no model is asked.
;;
;; Exit codes: 0 -- the queue leaves no file behind; 1 -- it does.

;;; Code:

(require 'cl-lib)
(require 'yeah-input)
(require 'yeah-session)

(defconst yeah-check--cycles 12
  "How many times a queue is filled and emptied.
The number is a parameter of the check and not a constant of the kernel.")

(defun yeah-check--queue-path (session)
  "Return the path of the queue file of SESSION."
  (yeah-input--path (yeah-input--session-id session)))

(defun yeah-check--run ()
  "Fill and empty a queue many times and return what the directory holds."
  (let* ((root (make-temp-file "yeah-queue" t))
         (session (yeah-session-open "queue" root))
         (path (yeah-check--queue-path session))
         (result nil))
    (yeah-input-enqueue session
                         (list :kind 'ask :prompt "the question of the run"
                               :frozen nil))
    (let ((present (file-exists-p path)))
      (dotimes (_ (1- yeah-check--cycles))
        (yeah-input-take session 'ask)
        (yeah-input-enqueue session
                             (list :kind 'ask :prompt "the question of the run"
                                   :frozen nil)))
      (yeah-input-take session 'ask)
      (setq result
            (list :present-after-enqueue present
                  :present-after-empty (file-exists-p path)
                  :files (length (directory-files
                                  (file-name-directory path) nil "\\.eld\\'"))
                  :pending (yeah-input-pending session))))
    (ignore-errors (delete-directory root t t))
    result))

(defun yeah-check--failures (result)
  "Return the ways in which the queue leaves a file behind."
  (let ((failures nil))
    (unless (plist-get result :present-after-enqueue)
      (push "the queue of a session left no file when it was filled: the queue is not written"
            failures))
    (when (plist-get result :present-after-empty)
      (push "the file of the queue is still there after the queue emptied: the queues pile up"
            failures))
    (unless (> (plist-get result :files) 1)
      (push (format "the directory of the queues holds %d files after %d sessions: the queues pile up"
                    (plist-get result :files) yeah-check--cycles)
            failures))
    (unless (null (plist-get result :pending))
      (push "the queue of the session is not empty after the input was taken"
            failures))
    failures))

(let ((failures (yeah-check--failures (yeah-check--run))))
  (dolist (failure failures)
    (message "queue: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-an-empty-queue-leaves-no-file.el ends here
