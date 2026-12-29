;;; postmortem.el --- collect the evidence of one session -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; `scripts/dev postmortem SESSION [OUT]' collects into one directory the
;; evidence of one session: its journal, the flight-recorder spool of the
;; window, the service-log slice, and a summary whose every number comes
;; from `journal-query' with the command that measured it and the date.
;; It reads, never writes into the sources; it names what it could not
;; find instead of inventing it. The bundle is private life, not cargo:
;; it holds the journal as it is, and stays with the person.
;;
;; A session whose journal cannot be found answers blocked (2), never
;; green: a bundle without its journal is not evidence.
;;
;; Exit codes: 0 — the bundle holds the journal; 2 — blocked (no journal,
;; bad usage); 1 — a failure of the collection itself.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'subr-x)
(require 'yeah-product)
(require 'yeah-session)
(require 'yeah-journal-query)
(require 'yeah-debug)
(require 'yeah-service-log)

(defun yeah-postmortem--resolve-journal (session)
  "Return the path of the journal of SESSION, or nil.
SESSION is a path to a journal file, or the id of a session under the
data home or the session root."
  (cond
   ((and (or (string-match-p "/" session) (string-suffix-p ".jsonl" session))
         (file-regular-p session))
    (expand-file-name session))
   (t
    (let* ((home (and (boundp 'yeah-data-home) yeah-data-home))
           (candidates
            (delq nil
                  (list (and home
                             (expand-file-name
                              (concat "sessions/" session ".jsonl") home))
                        (expand-file-name
                         (concat "sessions/" session ".jsonl")
                         (yeah-session--default-root))))))
      (cl-find-if #'file-regular-p candidates)))))

(defun yeah-postmortem--copy (src dst)
  "Copy SRC to DST, returning t on success and nil when SRC is absent."
  (when (and src (file-exists-p src))
    (make-directory (file-name-directory dst) t)
    (copy-file src dst t)
    t))

(defun yeah-postmortem--spool (out)
  "Copy the flight-recorder spool into OUT/spool, returning the count."
  (let* ((dir (yeah-debug-directory))
         (files (and (file-directory-p dir)
                     (directory-files dir t "\\`[^.]")))
         (n 0))
    (dolist (f files)
      (when (file-regular-p f)
        (yeah-postmortem--copy
         f (expand-file-name (file-name-nondirectory f)
                             (expand-file-name "spool" out)))
        (setq n (1+ n))))
    n))

(defun yeah-postmortem--summary (journal out)
  "Write OUT/summary.txt from the fields of `journal-query'.
Every number carries the command that measured it and the date."
  (let* ((date (format-time-string "%Y-%m-%dT%H:%M:%SZ" nil t))
         (summary (yeah-journal-query-tool journal nil "summary"))
         (runs (yeah-journal-query-tool journal nil "runs"))
         (text (concat
                "postmortem summary — " date "\n"
                "journal: " journal "\n"
                "command: scripts/dev postmortem (journal-query mode=summary, mode=runs)\n\n"
                (plist-get summary :content) "\n\n"
                (plist-get runs :content) "\n")))
    (with-temp-file (expand-file-name "summary.txt" out)
      (insert text))))

(defun yeah-postmortem (session out)
  "Collect the evidence of SESSION into OUT.
Return the exit code: 0 the journal is in the bundle, 2 blocked."
  (let* ((journal (yeah-postmortem--resolve-journal session))
         (started (format-time-string "%Y-%m-%dT%H:%M:%SZ" nil t))
         (missing '()))
    (make-directory out t)
    (if (not journal)
        (progn
          (push (concat "journal of " session) missing)
          (message "postmortem: the journal of %s was not found — blocked" session))
      (yeah-postmortem--copy journal (expand-file-name "journal.jsonl" out))
      (yeah-postmortem--summary journal out))
    (let* ((spool-n (yeah-postmortem--spool out))
           (service-log (yeah-service-log-path))
           (service-p (yeah-postmortem--copy
                       service-log (expand-file-name "service-log.jsonl" out))))
      (unless service-p (push "service-log" missing))
      (when (zerop spool-n) (push "flight-recorder spool" missing))
      (with-temp-file (expand-file-name "manifest.json" out)
        (insert
         (json-encode
          (list :session session
                :started started
                :journal (or journal :null)
                :spool_count spool-n
                :service_log (if service-p t :false)
                :missing (vconcat missing))))
        (insert "\n"))
      (if journal
          (progn (message "postmortem: bundle %s (journal, spool %d, service-log %s)"
                          out spool-n (if service-p "yes" "no"))
                 0)
        2))))

(defun yeah-postmortem-cli ()
  "Run the collection from the environment, then exit with its code.
The session and the output directory ride `YEAH_POSTMORTEM_SESSION' and
`YEAH_POSTMORTEM_OUT': the batch command line is parsed after the file
loads, so the arguments cannot be read at load time."
  (let* ((session (getenv "YEAH_POSTMORTEM_SESSION"))
         (out-env (getenv "YEAH_POSTMORTEM_OUT"))
         (out (if (or (not out-env) (string-empty-p out-env))
                  (expand-file-name
                   (concat "postmortem-" (format-time-string "%Y%m%d-%H%M%S"))
                   default-directory)
                out-env)))
    (if (or (not session) (string-empty-p session))
        (progn (message "postmortem: usage: dev postmortem SESSION [OUT]") (kill-emacs 2))
      (kill-emacs (yeah-postmortem session out)))))

;;; postmortem.el ends here
