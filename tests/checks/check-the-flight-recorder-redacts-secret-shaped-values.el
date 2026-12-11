;;; check-the-flight-recorder-redacts-secret-shaped-values.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; A trace of an error can carry the data the error was told: a key
;; of a provider inside a message, a token inside a plist.  The kernel
;; does not log secrets, and the flight recorder is the kernel: a
;; secret-shaped run is redacted before it reaches the spool or the
;; report, while ordinary short values pass through.

;; Three things are checked here.
;;
;; 1. A key-shaped run in the data of an error reaches no trace file.
;; 2. The redaction marker reaches the trace, and short ordinary
;;    values survive it.
;; 3. The report the person sends carries the same redaction.

;; Exit codes: 0 -- the secrets stay out; 1 -- they do not.

;;; Code:

(require 'cl-lib)
(require 'yeah-debug)

(defconst yeah-check--secret-run
  "sk-SECRET0123456789abcdef0123456789"
  "A run shaped like a key; the check asserts it reaches no file.")

(let ((spool (make-temp-file "yeah-debug-redact" t))
      (reports (make-temp-file "yeah-debug-report" t))
      (failures nil))
  (let ((yeah-debug-directory spool))
    (yeah-debug-record-on)
    (condition-case nil
        (signal 'error
                (list (concat "the key is " yeah-check--secret-run
                              " and nothing else")))
      (error nil))
    (condition-case nil
        (signal 'error (list "the-ordinary-value"))
      (error nil))
    (yeah-debug-record-off)
    (let* ((files (yeah-debug--spool-files))
           (texts (mapcar #'yeah-debug--read-file files))
           (report (yeah-debug-dump-traces reports))
           (report-text (yeah-debug--read-file report)))
      (when (string-match-p "SECRET0123456789"
                            (apply #'concat texts))
        (push "the secret-shaped run reached a trace file" failures))
      (unless (string-match-p (regexp-quote "[redacted]")
                              (apply #'concat texts))
        (push "no trace names the redaction marker" failures))
      (unless (string-match-p "the-ordinary-value"
                              (apply #'concat texts))
        (push "the short ordinary value was redacted away" failures))
      (unless (string-match-p "Yeah flight recorder" report-text)
        (push "the report carries no header" failures))
      (when (string-match-p "SECRET0123456789" report-text)
        (push "the secret-shaped run reached the report" failures))
      (unless (string-match-p (regexp-quote "[redacted]") report-text)
        (push "the report names no redaction marker" failures))))
  (dolist (failure failures)
    (message "flight-recorder-redaction: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-flight-recorder-redacts-secret-shaped-values.el ends here
