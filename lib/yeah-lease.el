;;; yeah-lease.el --- one writer per task -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; A task has one writer.  The live run of 2026-12-30 started
;; session-2-c55bf7 on the same worktree while session-2-f9a4a8 was
;; still active: two agents wrote the same tree, and neither knew the
;; other existed.  The lease is the claim: a file under the data home
;; names the owner of a task key, and a second writer that finds a live
;; owner is refused with the owner named.  The lease is released when the
;; run reaches a terminal state, and a lease whose owner died is swept by
;; the next writer that finds it.

;;; Code:

(require 'cl-lib)
(require 'yeah-session)
;; The value of `yeah-data-home' is owned by the defcustom in
;; yeah-product.el.  This declaration only marks the variable special
;; for the byte compiler: a second defvar that carries a value wins the
;; load-order race when this file loads before yeah-product, the
;; product default never applies, and every session root then builds
;; under the process cwd -- the dead service of 2026-12-31 built its
;; sessions inside the read-only store of the orchestrator (wave i316).
(defvar yeah-data-home)

(defgroup yeah-lease nil
  "One writer per task."
  :group 'yeah)

(defcustom yeah-lease-directory-name "leases"
  "The directory of the task leases under `yeah-data-home'."
  :type 'string
  :group 'yeah-lease)

(defcustom yeah-lease-prompt-limit 8192
  "The characters of a prompt the task key reads.
A task key is the worktree and the prompt; the whole prompt is not
needed to tell two launches of one task apart, and a prompt of
megabytes is not a key anyone wants to hash twice."
  :type 'integer
  :group 'yeah-lease)

(defun yeah-lease-directory ()
  "Return the directory of the task leases, created when absent."
  (let ((directory (expand-file-name
                    (file-name-as-directory yeah-lease-directory-name)
                    (file-name-as-directory
                     (or (and (boundp 'yeah-data-home) yeah-data-home)
                         (expand-file-name "yeah/" user-emacs-directory))))))
    (make-directory directory t)
    (set-file-modes directory #o700)
    directory))

(defun yeah-lease--normalize-prompt (prompt)
  "Return PROMPT with its whitespace collapsed and its length bounded."
  (let ((text (if (stringp prompt) prompt (format "%S" prompt))))
    (setq text (replace-regexp-in-string "[[:space:]\n\r]+" " " text t t))
    (setq text (string-trim text))
    (if (> (length text) yeah-lease-prompt-limit)
        (substring text 0 yeah-lease-prompt-limit)
      text)))

(defun yeah-lease-key (cwd prompt)
  "Return the task key of CWD and PROMPT.
The key is the hash of the worktree and the normalized prompt: two
launches of one task in one worktree collide, and two different tasks
or two different worktrees do not."
  (let ((worktree (file-truename (or cwd default-directory)))
        (text (yeah-lease--normalize-prompt prompt)))
    (secure-hash 'sha256 (concat worktree "\n" text))))

(defun yeah-lease--path (key)
  "Return the lease file of KEY."
  (expand-file-name (format "%s.lease" key) (yeah-lease-directory)))

(defun yeah-lease--alive-p (pid)
  "Return non-nil when PID names a live process."
  (and (integerp pid) (> pid 0)
       (not (null (process-attributes pid)))))

(defun yeah-lease--read (path)
  "Return the lease plist stored at PATH, or nil when it cannot be read."
  (when (file-exists-p path)
    (condition-case nil
        (with-temp-buffer
          (insert-file-contents path)
          (goto-char (point-min))
          (read (current-buffer)))
      (error nil))))

(defun yeah-lease--write (path lease)
  "Write LEASE to PATH through a temporary file and an atomic rename.
The rename is the claim: a second writer that lost the race sees the
target and reads the winner."
  (let ((temporary (make-temp-file (format "yeah-lease-%s-" (emacs-pid))
                                   nil)))
    (with-temp-buffer
      (prin1 lease (current-buffer))
      (write-region (point-min) (point-max) temporary nil 'no-message))
    (set-file-modes temporary #o600)
    (rename-file temporary path nil)
    lease))

(defun yeah-lease--owner-text (lease)
  "Return the human name of the owner of LEASE."
  (format "pid %s, session %s"
          (or (plist-get lease :pid) "?")
          (or (plist-get lease :session) "?")))

(defun yeah-lease-sweep ()
  "Remove the leases whose owner is dead.
A sweep runs before a claim: a lease left by a process that died is a
claim nobody holds, and the next writer takes the task."
  (let ((directory (yeah-lease-directory)))
    (dolist (file (directory-files directory t "\\.lease\\'"))
      (let ((lease (yeah-lease--read file)))
        (when (and lease
                   (not (yeah-lease--alive-p (plist-get lease :pid))))
          (ignore-errors (delete-file file)))))))

(defun yeah-lease-acquire (key &optional owner)
  "Claim the task KEY for OWNER and return the lease.
OWNER is a plist with :pid and :session; the token of the claim is the
pid and the session together.  A live lease of another owner refuses
with the owner named; a dead lease is swept and the claim is taken; a
lease of the same owner is returned as it is, so the queued prompts of
one session do not block each other."
  (yeah-lease-sweep)
  (let* ((path (yeah-lease--path key))
         (pid (plist-get owner :pid))
         (session (plist-get owner :session))
         (lease (list :key key :pid pid :session session
                      :timestamp (float-time)
                      :emacs (emacs-pid)))
         (claimed nil))
    (let ((existing (yeah-lease--read path)))
      (when existing
        (cond
         ((and (yeah-lease--alive-p (plist-get existing :pid))
               (or (not (equal (plist-get existing :pid) pid))
                   (not (equal (plist-get existing :session) session))))
          (signal 'user-error
                  (list (format "yeah-lease: task %s is held by %s; one writer per task -- attach to that session or wait for it to end"
                                key (yeah-lease--owner-text existing)))))
         ((yeah-lease--alive-p (plist-get existing :pid))
          ;; The same owner asks again: the queued prompt of one
          ;; session is not a second writer.
          (setq claimed existing))
         (t
          (ignore-errors (delete-file path))))))
    (if claimed
        claimed
      (condition-case _err
          (yeah-lease--write path lease)
        (file-already-exists
         ;; The race: another writer claimed the key between the read and
         ;; the rename.  Read the winner and answer as the first read
         ;; would have answered.
         (let ((existing (yeah-lease--read path)))
           (signal 'user-error
                   (list (format "yeah-lease: task %s was claimed by %s while this writer claimed it; one writer per task"
                                 key (yeah-lease--owner-text existing)))))))
      lease)))

(defun yeah-lease-release (lease)
  "Release LEASE when its file still names the same owner.
A release that finds another owner's file leaves it alone: the lease
was swept and claimed, and the new owner holds the task."
  (when (and (listp lease) (plist-get lease :key))
    (let* ((path (yeah-lease--path (plist-get lease :key)))
           (existing (yeah-lease--read path)))
      (when (and existing
                 (equal (plist-get existing :pid)
                        (plist-get lease :pid))
                 (equal (plist-get existing :session)
                        (plist-get lease :session)))
        (ignore-errors (delete-file path)))))
  nil)

(provide 'yeah-lease)
;;; yeah-lease.el ends here
