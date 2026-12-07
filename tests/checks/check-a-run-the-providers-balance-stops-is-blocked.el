;;; check-a-run-the-providers-balance-stops-is-blocked.el --- the balance of the provider is not the failure of the agent -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The runs of 2026-12-07 asked the standing set of the benchmark for its
;; first measurement, and the provider answered both sides with HTTP 402
;; "insufficient balance": the journals of Yeah hold the error record of
;; it, and pi answers the same words in its own output.  The runner wrote
;; every row of that day as `failed', because the markers of the provider
;; knew the overload and the network and did not know the balance.  A
;; measurement that blames the agent for the wallet of the provider is a
;; measurement of nothing.
;;
;; The check drives the whole road of the shape.  The payload of the day
;; is read as a failure of the provider; the journal that carries it in an
;; error record is read the same way; a tool output that quotes the same
;; words is not (only the error records count); and the measurement of a
;; run whose journal holds the record is `blocked' even though the check
;; of the task failed on the untouched workspace.
;;
;; Exit codes: 0 -- the balance of the provider blocks the measurement;
;; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'json)

(defvar yeah-check--root
  (or (locate-dominating-file (or load-file-name buffer-file-name
                                  default-directory)
                              "spec.json")
      default-directory)
  "The root of the repository: the directory that holds `spec.json'.")

(load (expand-file-name "bench/run-bench.el" yeah-check--root))

(let* ((payload "(:type \"insufficient_balance_error\" :message \"insufficient balance (1008)\" :http_code \"402\")")
       (root (make-temp-file "yeah-check-balance-" t))
       (journal (expand-file-name "bench.jsonl" root))
       (failures nil))
  (unwind-protect
      (progn
        ;; The payload of the day names a failure of the provider.
        (let ((marker (yeah-bench--provider-error payload)))
          (unless (member marker '("insufficient_balance_error"
                                   "insufficient balance"))
            (push "the payload of the balance was not read as a failure of the provider"
                  failures)))
        ;; The journal that carries the record is read the same way.
        (with-temp-file journal
          (insert (json-encode (list (cons "type" "error")
                                     (cons "payload" payload)))
                  "\n"))
        (unless (member (yeah-bench--journal-provider-error journal)
                        '("insufficient_balance_error" "insufficient balance"))
          (push "the journal that holds the error record of the balance was not read as a failure of the provider"
                failures))
        ;; The measurement of such a run is blocked, whatever its check
        ;; said: the check of an untouched workspace fails, and the row
        ;; must still name the provider and not the agent.
        (let* ((task (car (yeah-bench--manifest)))
               (workspace (yeah-bench--workspace task)))
          (unwind-protect
              (let ((measurement
                     (yeah-bench--measure
                      "yeah"
                      (lambda (_task _workspace _prompt _session-root)
                        (list :outcome "ran"
                              :note "the turn ended in failed"
                              :journal journal
                              :provider-error
                              (yeah-bench--journal-provider-error journal)))
                      task workspace "a prompt" root)))
                (unless (equal (plist-get measurement :status) "blocked")
                  (push (format "the runner recorded %s for a run the balance of the provider stopped"
                                (plist-get measurement :status))
                        failures))
                (unless (string-match-p "insufficient_balance_error\\|insufficient balance"
                                        (plist-get measurement :reason))
                  (push "the row of the blocked run does not name the failure of the provider"
                        failures)))
            (ignore-errors (delete-directory workspace t))))
        ;; A tool output that quotes the same words is not an error
        ;; record: the refusal of a tool is an answer the model reads,
        ;; and not a provider that stopped the run.
        (with-temp-file journal
          (insert (json-encode (list (cons "type" "tool-end")
                                     (cons "payload" payload)))
                  "\n"))
        (when (yeah-bench--journal-provider-error journal)
          (push "a tool output that quotes the balance was read as a failure of the provider: only the error records count"
                failures)))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "balance: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-run-the-providers-balance-stops-is-blocked.el ends here
