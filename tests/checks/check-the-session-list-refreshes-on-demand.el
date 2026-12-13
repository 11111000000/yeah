;;; check-the-session-list-refreshes-on-demand.el --- the list refreshes -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The audit of 2026-12-13 found the session list promising `g
;; refreshes' in its empty state while `g' was bound nowhere: the
;; promise was a wish, not a command.  This check holds the promise:
;; the list binds `g' to `yeah-session-list-refresh', and the command
;; re-reads the index of the project into the live buffer, so a
;; session that appears on disk appears in the open list too.
;;
;; The verdict is decided by construction: the control of the claim
;; deletes the `g' binding from the keymap source, and the check then
;; fails by its own assertion, because the promise has no command
;; behind it.
;;
;; Exit codes: 0 -- the list refreshes on demand; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-session-list)

(defvar yeah-check--failures nil
  "The failures this check found.")

(let* ((root (make-temp-file "yeah-session-list-check" t))
       (sessions (expand-file-name "sessions" root))
       (journal-a (expand-file-name "wave-a.jsonl" sessions)))
  (make-directory sessions t)
  (with-temp-file journal-a
    (insert "{\"type\":\"header\",\"schema_version\":1,\"id\":0,"
            "\"timestamp\":\"2026-12-13T00:00:00+0000\","
            "\"session_id\":\"wave-a\"}\n"))
  (let ((buffer (yeah-session-list-open root)))
    (unwind-protect
        (with-current-buffer buffer
          ;; the command exists and g names it
          (unless (functionp 'yeah-session-list-refresh)
            (push "the refresh command does not exist" yeah-check--failures))
          (unless (eq (lookup-key yeah-session-list-mode-map (kbd "g"))
                      #'yeah-session-list-refresh)
            (push "g is not bound to the refresh command" yeah-check--failures))
          ;; a session that appears on disk appears in the live list
          (unless (= (length tabulated-list-entries) 1)
            (push (format "the fresh list held %s entries, expected 1"
                          (length tabulated-list-entries))
                  yeah-check--failures))
          (with-temp-file (expand-file-name "wave-b.jsonl" sessions)
            (insert "{\"type\":\"header\",\"schema_version\":1,\"id\":0,"
                    "\"timestamp\":\"2026-12-13T00:01:00+0000\","
                    "\"session_id\":\"wave-b\"}\n"))
          (yeah-session-list-refresh)
          (unless (= (length tabulated-list-entries) 2)
            (push (format "the refreshed list held %s entries, expected 2"
                          (length tabulated-list-entries))
                  yeah-check--failures))
          ;; an empty project keeps the hint its promise names
          (let* ((empty (make-temp-file "yeah-session-list-empty" t))
                 (empty-buffer (yeah-session-list-open empty)))
            (with-current-buffer empty-buffer
              (unless (string-match-p "g refreshes" (buffer-string))
                (push "the empty state lost the refresh hint of its promise"
                      yeah-check--failures)))
            (delete-directory empty t)))
      (delete-directory root t))))

(dolist (failure yeah-check--failures)
  (message "session-list-refresh: %s" failure))
(if yeah-check--failures
    (kill-emacs 1)
  (kill-emacs 0))

;;; check-the-session-list-refreshes-on-demand.el ends here
