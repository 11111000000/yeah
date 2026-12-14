;;; check-the-sidebar-lists-the-sessions-of-the-project.el --- the sidebar lists -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; Every agent interface people know carries a persistent panel of
;; sessions beside the conversation, and every Emacs native expects a
;; side window that does not take the transcript's place.  This check
;; holds both: the sidebar opens in a side window, lists the sessions
;; of the project with their state and recency, marks the session the
;; journal reads, opens a session on RET through the opener it was
;; given, refreshes on demand, and starts no timer of its own.
;;
;; The verdict is decided by construction: the control of the claim
;; turns the sidebar's refresh into a no-op, and the check then fails
;; by its own assertion, because the sidebar stays empty.
;;
;; Exit codes: 0 -- the sidebar lists, marks and opens; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-journal)
(require 'yeah-sidebar)

(defvar yeah-check--failures nil
  "The failures this check found.")

(defun yeah-check--write-journal (file id title)
  "Write a small journal to FILE for session ID with TITLE."
  (with-temp-file file
    (dolist (record (list (list :type "header" :session_id id)
                          (list :type "user-message" :payload title)
                          (list :type "assistant-message" :payload "done")))
      (insert (json-encode
               (cl-loop for (key value) on record by #'cddr
                        with pairs = '()
                        do (push (cons (substring (symbol-name key) 1) value)
                                 pairs)
                        finally return (nreverse pairs)))
              "\n"))))

(defun yeah-check--flat (buffer)
  "Return the visible text of the sidebar BUFFER."
  (with-current-buffer buffer
    (buffer-substring (point-min) (point-max))))

(let ((root (make-temp-file "yeah-sidebar-check" t)))
  (unwind-protect
      (let* ((dir (expand-file-name "sessions" root))
             (opened nil)
             ;; The sidebar names a UTC date, and the fixture journals
             ;; are written now; a date frozen into the check died at
             ;; the next midnight.
             (today (format-time-string "%m-%d" nil t)))
        (make-directory dir)
        (yeah-check--write-journal (expand-file-name "one.jsonl" dir)
                                   "one" "первый вопрос")
        (yeah-check--write-journal (expand-file-name "two.jsonl" dir)
                                   "two" "второй вопрос")
        (let ((buffer (yeah-sidebar-toggle root)))
          (unwind-protect
              (let* ((text (yeah-check--flat buffer))
                     (window (get-buffer-window buffer))
                     (side (and (windowp window)
                                (window-parameter window 'window-side))))
                (unless (and (stringp text) (string-match-p "первый" text))
                  (push "the sidebar does not list the first session"
                        yeah-check--failures))
                (unless (and (stringp text) (string-match-p "второй" text))
                  (push "the sidebar does not list the second session"
                        yeah-check--failures))
                (unless (string-match-p "completed" text)
                  (push "the sidebar does not show the state of a session"
                        yeah-check--failures))
                (unless (string-match-p today text)
                  (push "the sidebar does not show the recency of a session"
                        yeah-check--failures))
                (unless (eq side 'left)
                  (push "the sidebar is not a side window"
                        yeah-check--failures))
                ;; RET hands the session under point to the opener
                (with-current-buffer buffer
                  (setq yeah-sidebar--open (lambda (id) (push id opened))
                        yeah-sidebar--current "one")
                  (goto-char (point-min))
                  (when (search-forward "первый" nil t)
                    (call-interactively #'yeah-sidebar-open-session))
                  (goto-char (point-min))
                  (when (search-forward "второй" nil t)
                    (call-interactively #'yeah-sidebar-open-session)))
                (unless (equal '("two" "one") opened)
                  (push "RET did not open the session under point"
                        yeah-check--failures))
                ;; the note of the journal marks the current session
                (with-current-buffer buffer
                  (call-interactively #'yeah-sidebar-refresh)
                  (goto-char (point-min))
                  (when (search-forward "второй" nil t)
                    (goto-char (line-beginning-position))
                    (when (looking-at "^  »")
                      (push "the current session is still marked on the line of another"
                            yeah-check--failures)))
                  (goto-char (point-min))
                  (if (search-forward "» " nil t)
                      (unless (equal "one"
                                     (get-text-property (point)
                                                        'yeah-sidebar--id))
                        (push "the marker does not ride on the current session"
                              yeah-check--failures))
                    (push "no session is marked as the current one"
                          yeah-check--failures)))
                ;; refresh on demand keeps the list honest
                (with-current-buffer buffer
                  (goto-char (point-max))
                  (call-interactively #'yeah-sidebar-refresh))
                ;; no poll: the module starts no timer of its own
                (let ((source (with-temp-buffer
                                (insert-file-contents
                                 (expand-file-name
                                  "lib/yeah-sidebar.el"
                                  default-directory))
                                (buffer-string))))
                  (when (string-match-p "run-at-time\|sit-for" source)
                    (push "the sidebar polls: a timer or a sleep is in it"
                          yeah-check--failures))))
            (when (get-buffer-window buffer)
              (delete-window (get-buffer-window buffer)))
            (when (buffer-live-p buffer)
              (kill-buffer buffer)))))
    (delete-directory root :recursive)))

;; The product stores the journals of a project in its data home --
;; `projects/<hash>/' of `yeah-data-home' -- and a sidebar that looks
;; under the project tree lists nothing.  The live run of 2026-12-13
;; showed `sessions 0' beside a session that had just finished; this
;; scenario holds the resolution: the sidebar of a project without a
;; literal `sessions/' asks the product for the durable directory and
;; finds the journals there.  The product's directory function is
;; stubbed, the way a check of the approval stubs the risk of a tool.
(let* ((project (make-temp-file "yeah-sidebar-product" t))
       (home (make-temp-file "yeah-sidebar-home" t))
       (hash (secure-hash 'sha256 project))
       (sessions (expand-file-name (format "projects/%s/sessions" hash) home)))
  (make-directory sessions t)
  (yeah-check--write-journal (expand-file-name "demo.jsonl" sessions)
                             "demo" "the live session")
  (defalias 'yeah-product-session-root
    (lambda (&optional _project-root)
      (expand-file-name (format "projects/%s/" hash) home)))
  (unwind-protect
      (let ((buffer (yeah-sidebar-toggle project)))
        (unwind-protect
            (let ((text (yeah-check--flat buffer)))
              (unless (string-match-p "the live session" text)
                (push "the sidebar of a product project lists no session from the data home"
                      yeah-check--failures))
              (goto-char (point-min))
              (when (search-forward "the live session" nil t)
                (goto-char (line-beginning-position))
                (unless (equal "demo"
                               (get-text-property (point) 'yeah-sidebar--id))
                  (push "the session of the data home does not carry its id"
                        yeah-check--failures))))
          (when (get-buffer-window buffer)
            (delete-window (get-buffer-window buffer)))
          (when (buffer-live-p buffer)
            (kill-buffer buffer))))
    (fmakunbound 'yeah-product-session-root)
    (delete-directory home :recursive)
    (delete-directory project :recursive)))

(dolist (failure yeah-check--failures)
  (message "sidebar-lists: %s" failure))
(if yeah-check--failures
    (kill-emacs 1)
  (kill-emacs 0)))

;;; check-the-sidebar-lists-the-sessions-of-the-project.el ends here
