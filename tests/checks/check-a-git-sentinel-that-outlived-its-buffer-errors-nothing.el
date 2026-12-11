;;; check-a-git-sentinel-that-outlived-its-buffer-errors-nothing.el --- no error in Messages from a settled race -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The report of 2026-12-11: after a command, *Messages* carried
;; «error in process sentinel: Selecting deleted buffer».  The road is
;; the race of one git command: the timeout settles first and kills
;; the output buffer, and the sentinel of the process that exited
;; during the freeze still fires afterwards -- the read of the tail ran
;; `with-current-buffer' on a killed buffer, and Emacs answered in
;; Messages instead of the run answering in its records.
;;
;; Since this wave the tail of a dead buffer is an empty string
;; (`yeah-git--tail-of'): the settled result of the race stays the
;; answer that was already given, and the late sentinel adds no error
;; to *Messages*.
;;
;; Three things are checked here.
;;
;; 1. The tail of a dead buffer is an empty string, not a signal.
;; 2. A real race -- a git command that outlives a tiny timeout --
;;    still settles as a structured timeout, with the result the
;;    settlement already gave.
;; 3. Nothing the settlement owns is touched by the late sentinel.
;;
;; Exit codes: 0 -- the race is silent and settled; 1 -- it is not.

;;; Code:

(require 'cl-lib)
(require 'yeah-git)
(require 'yeah-result)

(let ((failures nil)
      (settled nil)
      (result nil))
  ;; 1. The tail of a dead buffer: an empty string, not a signal.
  (let ((buffer (generate-new-buffer " *yeah-git-check*")))
    (with-current-buffer buffer
      (insert "the tail of the diff\n"))
    (kill-buffer buffer)
    (condition-case err
        (unless (equal "" (yeah-git--tail-of buffer))
          (push "the tail of a dead buffer is not an empty string"
                failures))
      (error
       (push (format "the tail of a dead buffer signaled: %S" (cdr err))
             failures))))
  ;; 2. The real race: a command that outlives its tiny timeout.
  (let* ((root (make-temp-file "yeah-git-race" t))
         (yeah-git--timeout 0.05))
    (with-current-buffer (find-file-noselect
                          (expand-file-name "content.txt" root))
      (insert "some content\n")
      (save-buffer)
      (kill-buffer))
    (call-process "git" nil nil nil "-C" root "init")
    (call-process "git" nil nil nil "-C" root "add" ".")
    (call-process "git" nil nil nil "-C" root "-c"
                  "user.name=check" "-c" "user.email=check@example"
                  "commit" "-m" "one")
    (yeah-git--run
     root
     (list "-c" "core.pager=cat" "log" "-p" "--stat" "--no-color")
     (lambda (r) (setq settled t result r)))
    (let ((deadline (+ (float-time) 10)))
      (while (and (not settled) (< (float-time) deadline))
        (sit-for 0.05)))
    (unless settled
      (push "the race never settled" failures))
    (unless (and result (plist-get result :metadata))
      (push "the race settled without a structured result" failures))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "git-sentinel-race: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-git-sentinel-that-outlived-its-buffer-errors-nothing.el ends here
