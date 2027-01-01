;;; yeah-sidebar.el --- the sessions of the project beside the transcript -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The sidebar is the navigation surface of Yeah: a side window that
;; lists the sessions of the project with their state and recency,
;; marks the session the journal is reading, and opens a session on
;; RET.  It refreshes on demand -- `g', the toggle, or the note an
;; open journal leaves -- and never by a poll: no timer is started
;; here and no journal is watched.  The list itself is the light
;; index of `yeah-sessions' -- the head and the tail of each journal,
;; never the whole file -- paid once per refresh, not per second.

;;; Code:

(require 'cl-lib)
(require 'yeah-faces)
(require 'yeah-i18n)
(require 'yeah-mode-line)
(require 'yeah-sessions)

(declare-function yeah-product-open "yeah-product")

(defgroup yeah-sidebar nil
  "The session sidebar of Yeah."
  :group 'yeah)

(defcustom yeah-sidebar-window-width 34
  "The width of the sidebar window, in columns."
  :type 'natnum
  :group 'yeah-sidebar)

(defvar-local yeah-sidebar--root nil
  "The project root whose sessions this sidebar lists.")

(defvar-local yeah-sidebar--current nil
  "The session id the journal of this sidebar is reading.")

(defvar-local yeah-sidebar--open nil
  "Function called with a session id when RET opens a session.
Interactive use leaves it nil and opens through `yeah-product'.")

(defun yeah-sidebar--open-session-1 (id)
  "Open session ID through this sidebar's opener or the product."
  (if (functionp yeah-sidebar--open)
      (funcall yeah-sidebar--open id)
    (require 'yeah-product nil t)
    (if (fboundp 'yeah-product-open)
        ;; The pick of a session is a request for input: the composer of
        ;; the session opens whatever the session's age is (wave i198).
        (yeah-product-open yeah-sidebar--root
                           nil nil nil nil nil nil id t)
      (user-error (yeah-tr "No session opener is available")))))

(defun yeah-sidebar--short-title (title)
  "Return the first line of TITLE, at most 40 columns."
  (let* ((text (format "%s" (or title "")))
         (first (or (car (split-string text "\n" t "[ \t]*\r?\n[ \t]*")) text)))
    (truncate-string-to-width (string-trim first) 40 nil nil "…")))

(defun yeah-sidebar--state-face (state)
  "Return the semantic face of a sidebar STATE."
  (cond
   ((memq state '(running awaiting-approval)) 'yeah-faces-running)
   ((eq state 'completed) 'yeah-faces-success)
   ((memq state '(error unfinished cancelled)) 'yeah-faces-warning)
   (t 'yeah-faces-metadata)))

(defun yeah-sidebar--session-root (root)
  "Return the durable session directory of ROOT.
The journals of a project live in the `sessions/' directory of the
durable root.  The product stores the journals of a project in its data
home --
`projects/<hash>/' of `yeah-data-home' -- not in the project tree,
and a sidebar that looks under the project lists nothing: the live
run of 2026-12-13 showed `sessions 0' beside a session that had just
finished.  A root that already carries a literal `sessions/' is a
session root and is returned unchanged; anything else asks the
product for the durable directory, when the product is loaded."
  (if (file-directory-p (expand-file-name "sessions" root))
      root
    (if (fboundp 'yeah-product-session-root)
        (yeah-product-session-root root)
      root)))

(defun yeah-sidebar--line (session current-p)
  "Return one sidebar line for SESSION.
CURRENT-P marks the session the journal is reading."
  (let* ((id (format "%s" (plist-get session :id)))
         (title (yeah-sidebar--short-title (plist-get session :title)))
         (status (plist-get session :status))
         (state (yeah-mode-line--state-word (or status 'unknown)))
         (mtime (plist-get session :mtime))
         (when (if (or (numberp mtime) (consp mtime))
                   (format-time-string "%m-%d %H:%M" mtime t)
                 "---"))
         (prefix (if current-p "» " "  "))
         (title-face (if current-p 'bold 'yeah-faces-metadata))
         (text
          (concat
           (propertize prefix 'face 'yeah-faces-dimmed)
           (propertize state 'face (yeah-sidebar--state-face status)
                 'help-echo
                 (when (memq status '(running awaiting-approval))
                   (yeah-tr "the journal ends mid-run; the run may be dead - open the session to see")))
           "  "
           (propertize title 'face title-face)
           "  "
           (propertize when 'face 'yeah-faces-dimmed))))
    (propertize (concat text "\n")
                'yeah-sidebar--id id
                'rear-nonsticky t)))

(defun yeah-sidebar--render (buffer)
  "Render the session list of BUFFER's root into BUFFER.
Return the number of sessions listed."
  (let* ((root (buffer-local-value 'yeah-sidebar--root buffer))
         (current (buffer-local-value 'yeah-sidebar--current buffer))
         (sessions (sort (yeah-sessions-index-light root)
                         (lambda (a b)
                           (not (time-less-p
                                 (plist-get a :mtime)
                                 (plist-get b :mtime)))))))
    (with-current-buffer buffer
      (let ((inhibit-read-only t))
        (erase-buffer)
        (if (null sessions)
            (insert (propertize
                     (yeah-tr "No Yeah sessions under %s/sessions\n"
                             (or root (yeah-tr "this project")))
                     'face 'yeah-faces-metadata))
          (dolist (session sessions)
            (insert (yeah-sidebar--line
                     session (equal (plist-get session :id) current)))))
        (goto-char (point-min))))
    (length sessions)))

(defun yeah-sidebar--buffer (&optional root)
  "Return the sidebar buffer for ROOT, creating it if needed."
  (or (get-buffer "*Yeah Sidebar*")
      (with-current-buffer (get-buffer-create "*Yeah Sidebar*")
        (yeah-sidebar-mode)
        (setq yeah-sidebar--root (or root default-directory))
        (current-buffer))))

(defun yeah-sidebar--window ()
  "Return the live sidebar window, or nil."
  (when-let* ((buffer (get-buffer "*Yeah Sidebar*")))
    (get-buffer-window buffer)))

(defun yeah-sidebar-refresh ()
  "Refresh the session list of the sidebar."
  (interactive)
  (let ((buffer (get-buffer "*Yeah Sidebar*")))
    (if (not buffer)
        (user-error (yeah-tr "No Yeah sidebar is open"))
      (let ((count (yeah-sidebar--render buffer)))
        (with-current-buffer buffer
          (setq mode-line-format
                (yeah-mode-line-count "sessions" count))
          (force-mode-line-update))))))

;;;###autoload
(defun yeah-sidebar-show (&optional root)
  "Show the Yeah session sidebar for ROOT beside the journal.
The sidebar that is already open stays where it is: the road is
idempotent, an open never closes what the person left open.  The
sidebar lists the sessions of the project, marks the one the journal
is reading and opens one on RET.  It refreshes here and on `g' --
never on a timer.  Return the sidebar buffer."
  (let* ((raw (or root
                  (bound-and-true-p yeah-product--root)
                  (when (fboundp 'project-current)
                    (when-let* ((project (project-current nil default-directory)))
                      (project-root project)))
                  default-directory))
         (root (yeah-sidebar--session-root raw))
         (buffer (yeah-sidebar--buffer root))
         (count 0))
    (with-current-buffer buffer
      (setq yeah-sidebar--root (expand-file-name root)))
    (setq count (yeah-sidebar--render buffer))
    (with-current-buffer buffer
      (setq mode-line-format
            (yeah-mode-line-count "sessions" count))
      (unless (window-live-p (yeah-sidebar--window))
        (if (yeah-layout-side-window-fits-p yeah-sidebar-window-width)
            (display-buffer
             buffer
             `(display-buffer-in-side-window
               (side . left) (slot . 0)
               (window-width . ,yeah-sidebar-window-width)))
          ;; a narrow frame: the list takes the page's screen, and the
          ;; close brings the journal back
          (let ((window (yeah-layout--main-window)))
            (set-window-parameter window 'yeah-sidebar-return
                                  (window-buffer window))
            (set-window-buffer window buffer))))
      (current-buffer))))

;;;###autoload
(defun yeah-sidebar-toggle (&optional root)
  "Toggle the Yeah session sidebar for ROOT.
With the sidebar open, close it; with it closed, open it beside the
journal.  The sidebar lists the sessions of the project, marks the
one the journal is reading and opens one on RET.  It refreshes here
and on `g' -- never on a timer."
  (interactive)
  (let ((window (yeah-sidebar--window)))
    (if (window-live-p window)
        (if (window-parameter window 'yeah-sidebar-return)
            ;; the page road: the list took the screen, the close
            ;; brings the journal back
            (progn
              (set-window-buffer window
                                 (window-parameter window
                                                   'yeah-sidebar-return))
              (set-window-parameter window 'yeah-sidebar-return nil))
          (delete-window window))
      (yeah-sidebar-show root))))

(defun yeah-sidebar-note-current (root id)
  "Set the session ID that the journal of ROOT is showing.
The note refreshes a sidebar that is already open; a closed sidebar
stays closed -- navigation follows the person, not the other way."
  (when-let* ((buffer (get-buffer "*Yeah Sidebar*")))
    (with-current-buffer buffer
      (setq yeah-sidebar--current id)
      (when (and root (not (string-empty-p root))
                 (equal yeah-sidebar--root
                        (expand-file-name (yeah-sidebar--session-root root))))
        (yeah-sidebar--render buffer)
        (force-mode-line-update)))))

(defun yeah-sidebar-open-session ()
  "Open the session under point through the sidebar."
  (interactive)
  (unless (derived-mode-p 'yeah-sidebar-mode)
    (user-error (yeah-tr "Not in the Yeah sidebar")))
  (let ((id (get-text-property (point) 'yeah-sidebar--id)))
    (unless id
      (user-error (yeah-tr "No session is under point")))
    (yeah-sidebar--open-session-1 id)))

(defvar-keymap yeah-sidebar-mode-map
  :doc "Keymap of the Yeah sidebar."
  "RET" #'yeah-sidebar-open-session
  "g" #'yeah-sidebar-refresh
  "q" #'bury-buffer)

(define-derived-mode yeah-sidebar-mode special-mode "Yeah-Sidebar"
  "A side window that lists the sessions of one Yeah project."
  (setq buffer-read-only t)
  (setq header-line-format
        (list (propertize (yeah-tr "Yeah sessions") 'face 'mode-line-emphasis)
              "  "
              (propertize (yeah-tr "RET open · g · q")
                          'face 'shadow
                          'help-echo (yeah-tr "RET open · g refresh · q close"))))
  (yeah-faces-adopt))

(provide 'yeah-sidebar)
;;; yeah-sidebar.el ends here
