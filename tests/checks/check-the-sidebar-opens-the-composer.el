;;; check-the-sidebar-opens-the-composer.el --- RET opens the input -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it under the terms of
;; the Apache License, Version 2.0.

;;; Commentary:
;;
;; The pick of a session in the sidebar is a request for input: RET on
;; any session -- resumed ones included -- opens the composer of that
;; session in the bottom window of the layout.  A fresh session already
;; opened the composer; the resumed one used to open nothing, and the
;; person who picked a session to type into it had to find the input
;; key first.
;;
;; The check walks the real road: a resumed session on disk (a journal
;; with a person message), the sidebar's own opener, and the verdict --
;; the composer window of that session is live.  The control bites by
;; construction: the sed that removes the forced compose from the
;; sidebar's call leaves the resumed session without a composer, and
;; the check fails by its own assertion.
;;
;; Exit codes: 0 -- RET opens the composer of any session; 1 -- it does
;; not.

;;; Code:

(require 'cl-lib)
(require 'yeah-layout)
(require 'yeah-product)
(require 'yeah-sidebar)

(defvar yeah-check--failures nil
  "The failures this check found.")

(defun yeah-check--reset-frame ()
  "Delete every side window and leave one plain window."
  (dolist (window (window-list))
    (when (window-parameter window 'window-side)
      (ignore-errors (delete-window window))))
  (ignore-errors (delete-other-windows)))

(defun yeah-check--write-resumed-session (root id)
  "Write the journal of a RESUMED session (a person message) under ROOT."
  (let* ((session-root (yeah-product-session-root root))
         (dir (expand-file-name "sessions" session-root)))
    (make-directory dir t)
    (with-temp-file (expand-file-name (concat id ".jsonl") dir)
      (insert (format "%s\n"
                      (json-encode
                       (list (cons "type" "header")
                             (cons "id" 0)
                             (cons "schema_version" 1)
                             (cons "session_id" id)
                             (cons "timestamp" "2026-12-20T09:00:00+0000")
                             (cons "cwd" root))))
              (format "%s\n"
                      (json-encode
                       (list (cons "type" "user-message")
                             (cons "id" 1)
                             (cons "schema_version" 1)
                             (cons "session_id" id)
                             (cons "timestamp" "2026-12-20T09:00:10+0000")
                             (cons "payload" "Возобнови меня и дай ввод"))))))))

(require 'json)

(let* ((root (make-temp-file "yeah-sidebar-compose-" t))
       (id "sidebar-compose-check")
       (yeah-product-compose-on-open t))
  (yeah-check--reset-frame)
  (unwind-protect
      (progn
        ;; a resumed session: the journal carries a person message
        (yeah-check--write-resumed-session root id)
        ;; RET in the sidebar: the opener of the sidebar itself
        (let ((default-directory root))
          (let ((sidebar (yeah-sidebar--buffer root)))
            (with-current-buffer sidebar
              (setq yeah-sidebar--root (expand-file-name root)))
            (with-current-buffer sidebar
              (yeah-sidebar--open-session-1 id))))
        ;; the composer of THAT session is live in the bottom window
        (let ((window (yeah-layout-composer-window))
              (expected (format "*Yeah Compose: %s*" id)))
          (unless (window-live-p window)
            (push "the sidebar opened no composer window"
                  yeah-check--failures))
          (when (window-live-p window)
            (unless (equal (buffer-name (window-buffer window)) expected)
              (push (format "the composer of the session is missing: %S"
                            (buffer-name (window-buffer window)))
                    yeah-check--failures))
            (with-current-buffer (window-buffer window)
              (unless (derived-mode-p 'yeah-compose-mode)
                (push "the opened composer is not a composer"
                      yeah-check--failures)))))
        ;; the journal of the session is in the main window
        (let ((main (yeah-layout--main-window)))
          (unless (and main
                       (with-current-buffer (window-buffer main)
                         (derived-mode-p 'yeah-journal-mode)))
            (push "the session did not open in the main window"
                  yeah-check--failures))))
    ;; cleanup: the buffers the opener made, then the frame
    (dolist (buffer (buffer-list))
      (when (and (buffer-live-p buffer)
                 (or (with-current-buffer buffer
                       (derived-mode-p 'yeah-journal-mode))
                     (with-current-buffer buffer
                       (derived-mode-p 'yeah-compose-mode))
                     (string-match-p "\\`\\*Yeah" (buffer-name buffer))
                     (string-match-p "\\`\\*Sidebar" (buffer-name buffer))))
        (ignore-errors (kill-buffer buffer))))
    (yeah-check--reset-frame)
    (ignore-errors (delete-directory root t))))

(dolist (failure yeah-check--failures)
  (message "sidebar-composer: %s" failure))
(if yeah-check--failures
    (kill-emacs 1)
  (kill-emacs 0))

;;; check-the-sidebar-opens-the-composer.el ends here
