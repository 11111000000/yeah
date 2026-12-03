;;; check-agents-md-is-compact.el --- the entry point stays compact -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; AGENTS.md is the entry point that every reader and every agent reads
;; first.  A file that grows without bound stops being an entry point: it
;; becomes a second copy of the state that `docs/STATUS.md' and
;; `docs/PLAN.md' already carry, and every session of every agent pays for
;; the copy in tokens.
;;
;; The check bounds the file at twenty thousand bytes and requires it to
;; name the three documents of the live state: `docs/STATUS.md',
;; `docs/PLAN.md' and `docs/LIVE-EVIDENCE.md'.  The control appends filler
;; over the bound to prove that the check sees the growth.
;;
;; Exit codes: 0 -- the entry point is compact and names the live state;
;; 1 -- it is not.

;;; Code:

(require 'cl-lib)

(let* ((bytes (nth 7 (file-attributes "AGENTS.md")))
       (text (with-temp-buffer
               (insert-file-contents "AGENTS.md")
               (buffer-string)))
       (failures nil))
  (unless (and bytes (< bytes 20000))
    (push (format "AGENTS.md is %S bytes; the entry point is bound at 20000"
                  bytes)
          failures))
  (dolist (doc '("docs/STATUS.md" "docs/PLAN.md" "docs/LIVE-EVIDENCE.md"))
    (unless (string-match-p (regexp-quote doc) text)
      (push (format "AGENTS.md does not name %s, the document that carries the live state" doc)
            failures)))
  (dolist (failure failures)
    (message "agents-md: %s" failure))
  (kill-emacs (if failures 1 0)))

;;; check-agents-md-is-compact.el ends here
