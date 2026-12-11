;;; check-every-whole-read-in-lib-is-registered.el --- every whole read of the kernel is a named decision -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can use it under the terms of the
;; Apache License, Version 2.0.

;;; Commentary:
;;
;; The audit of 2026-12-11 walked every `insert-file-contents' of lib/
;; and found the reads that name no bound: the body of a skill, the
;; specification of the digest.  The waves of the day bounded both, and
;; this check keeps the door shut: a read that names no byte window is
;; a whole read, and a whole read is a decision -- the registry below
;; carries every one of them with the reason it is accepted.
;;
;; A new whole read that is not registered fails this check; a registry
;; entry whose read is gone fails it too.  The registry is exact in
;; both directions, so it cannot rot into a list that names nothing.
;;
;; The control of the claim is the window of the body of a skill taken
;; out: the read becomes whole, the file is not in the registry, and
;; the check must fail by its own comparison.
;;
;; Exit codes: 0 -- every whole read is registered; 1 -- one is not.

;;; Code:

(require 'cl-lib)

(defun yeah-check--root ()
  "Return the root of the project."
  (expand-file-name default-directory))

;; The registry: the number of whole reads each module holds, and the
;; reason every one of them is accepted.  A reader that reads a file
;; past a named bound in the same function is here with the bound it
;; names; a reader whose file is bounded by its writer is here with the
;; writer; a reader whose semantics need the whole text says so.
(defconst yeah-check--whole-read-registry
  '(("yeah-acp.el" . 1)            ; the kernel stamps itself: the digest of its own source, bounded by being source
    ("yeah-agent.el" . 2)          ; the preset files of the person, curated
    ("yeah-client.el" . 1)         ; the port file: one number
    ("yeah-diff.el" . 1)           ; the diff of a file is the diff of its whole text
    ("yeah-digest.el" . 2)         ; the head under its window; the spec guarded by a refusal
    ("yeah-doctor-ui.el" . 2)      ; the cgroup files of the kernel
    ("yeah-edit.el" . 1)           ; the text of an edit is the whole text
    ("yeah-emacs.el" . 1)          ; a 2 MiB size check in the same function
    ("yeah-files.el" . 2)          ; the read under its window; the grep under 1 MiB
    ("yeah-input.el" . 1)          ; a size check in the same function
    ("yeah-journal-query.el" . 1)  ; the journal under the query window
    ("yeah-perm.el" . 1)           ; the rules of the person, read by the door that decides them
    ("yeah-proc.el" . 1)           ; the stat file of a process: the kernel bounds it
    ("yeah-refactor.el" . 1)       ; the occurrences of a rename need the whole text
    ("yeah-service.el" . 1)        ; the cmdline of a process: the kernel bounds it
    ("yeah-session.el" . 2)        ; the session index and the metadata of a run
    ("yeah-sessions.el" . 1)       ; the log of a session, read whole by the list
    ("yeah-trash.el" . 1)          ; the info file of the trash
    ("yeah-version.el" . 1)        ; the token of a file is the hash of its whole text
    ("yeah-xref.el" . 1))          ; the definitions of a name need the whole text
  "The whole reads of lib/, as (FILE . COUNT) pairs, with the reason in the comment.")

(defun yeah-check--whole-reads (file)
  "Return the number of whole reads in FILE.
A read that names BEG and LIMIT is a window; a read that names no bound
reads the whole file."
  (with-temp-buffer
    (insert-file-contents file)
    (let ((reads 0))
      (goto-char (point-min))
      (while (re-search-forward "(insert-file-contents\\(-literally\\)?[ \t\n]"
                                nil t)
        (let ((start (match-beginning 0))
              (form nil))
          (goto-char start)
          (condition-case nil
              (progn
                (forward-sexp 1)
                (setq form (read (buffer-substring-no-properties
                                  start (point)))))
            (error (setq form nil)))
          (when (and (listp form) (< (length form) 5))
            (setq reads (1+ reads)))))
      reads)))

(let* ((lib (expand-file-name "lib" (yeah-check--root)))
       (files (directory-files lib t "\\.el\\'"))
       (actual nil)
       (failures nil))
  (dolist (file (sort files #'string<))
    (let ((count (yeah-check--whole-reads file)))
      (when (> count 0)
        (push (cons (file-name-nondirectory file) count) actual))))
  (setq actual (nreverse actual))
  ;; a whole read that is not registered.
  (dolist (entry actual)
    (let ((registered (cdr (assoc (car entry)
                                  yeah-check--whole-read-registry))))
      (unless (equal registered (cdr entry))
        (push (format "%s holds %d whole read(s), the registry says %S"
                      (car entry) (cdr entry) registered)
              failures))))
  ;; a registry entry whose read is gone.
  (dolist (entry yeah-check--whole-read-registry)
    (let ((count (cdr (assoc (car entry) actual))))
      (unless (equal count (cdr entry))
        (push (format "the registry names %d whole read(s) of %s, the module holds %S"
                      (cdr entry) (car entry) count)
              failures))))
  (dolist (failure failures)
    (message "whole-reads: %s" failure))
  (if failures
      (kill-emacs 1)
    (message "check: every whole read in lib is registered")
    (kill-emacs 0)))

;;; check-every-whole-read-in-lib-is-registered.el ends here
