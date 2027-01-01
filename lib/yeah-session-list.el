;;; yeah-session-list.el --- browse Yeah sessions -*- lexical-binding: t; -*-

;; Copyright (C) 2026  Petr Kosov
;;
;; Part of Yeah.

;;; Commentary:
;;
;; Sessions are durable text, not disposable chat history.  The list shows
;; what exists and lets the person open one; it deliberately offers no
;; delete or rewrite operation.

;;; Code:

(require 'cl-lib)
(require 'tabulated-list)
(require 'yeah-faces)
(require 'yeah-i18n)
(require 'yeah-layout)
(require 'yeah-mode-line)
(require 'yeah-sessions)

(defgroup yeah-session-list nil
  "Browsing Yeah sessions."
  :group 'yeah)

(defvar-local yeah-session-list--root nil
  "The session data root shown in the current list.")

(defvar-local yeah-session-list--open nil
  "Function called with a selected session id.")

(defun yeah-session-list--time (mtime)
  "Return a readable representation of MTIME.
MTIME is the modification time of a journal as `file-attributes'
reports it: an Emacs time value, not a number.  A number is still
accepted and names seconds since the epoch."
  (if (and mtime (or (numberp mtime) (consp mtime)))
      (format-time-string "%Y-%m-%d %H:%M" mtime t)
    ""))

(defun yeah-session-list--short-title (title)
  "Return the first line of TITLE, at most 40 columns.
A session's name is a line, not a whole prompt."
  (let* ((text (format "%s" (or title "")))
         (first (if (string-match "\\`\\([^\n]*\\)" text)
                    (match-string 1 text)
                  text)))
    (truncate-string-to-width (string-trim first) 40 nil nil "…")))

(defun yeah-session-list--status-face (state)
  "Return the semantic face of a session list STATE."
  (cond
   ((memq state '(running awaiting-approval)) 'yeah-faces-running)
   ((eq state 'completed) 'yeah-faces-success)
   ((memq state '(error unfinished cancelled)) 'yeah-faces-warning)
   (t 'yeah-faces-metadata)))

(defun yeah-session-list--entry (session)
  "Return the tabulated-list entry for SESSION."
  (let ((state (or (plist-get session :status) 'unknown)))
    (list (plist-get session :id)
          (vector (propertize
                   (yeah-session-list--short-title
                    (or (plist-get session :title)
                        (plist-get session :id)))
                   'help-echo (format "%s" (or (plist-get session :title)
                                                (plist-get session :id))))
                  (yeah-session-list--time (plist-get session :mtime))
                  (propertize
                   (yeah-mode-line--state-word state)
                   'face (yeah-session-list--status-face state)
                   'help-echo
                   (when (memq state '(running awaiting-approval))
                     (yeah-tr "the journal ends mid-run; the run may be dead - open the session to see")))
                  (format "%s" (or (plist-get session :model) "-"))
                  (format "%s" (or (plist-get session :placement) "-"))))))

(defun yeah-session-list-open-session ()
  "Open the selected session through the list's callback."
  (interactive)
  (unless (derived-mode-p 'yeah-session-list-mode)
    (user-error (yeah-tr "Not in a Yeah session list")))
  (let ((id (tabulated-list-get-id)))
    (unless id
      (user-error (yeah-tr "No session is selected")))
    (if (functionp yeah-session-list--open)
      (funcall yeah-session-list--open id)
      (user-error (yeah-tr "No session opener is configured")))))

(defun yeah-session-list--tap (event)
  "Open the session of the row tapped in EVENT.
A tap answers finger and stylus alike; the list of sessions is a
touch screen, and RET is a key the phone does not carry (the walk
of 2026-12-22).  The tap sets point from the event and walks the
road of RET -- one implementation of the open, two roads in."
  (interactive "e")
  (mouse-set-point event)
  (yeah-session-list-open-session))

(defvar yeah-session-list-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "RET") #'yeah-session-list-open-session)
    (define-key map (kbd "g") #'yeah-session-list-refresh)
    (define-key map [mouse-1] #'yeah-session-list--tap)
    (define-key map [down-mouse-1] #'yeah-session-list--tap)
    (define-key map [mouse-3] #'yeah-session-list--tap)
    map)
  "Keymap for `yeah-session-list-mode'.")

(defun yeah-session-list--format (sessions)
  "Return the tabulated-list format for SESSIONS.
The Model and Placement columns ride only when a journal of this
project carries them: a column that holds nothing but dashes is a
column that answers no question."
  (let ((base (vector (list (yeah-tr "Session") 30 t)
                      (list (yeah-tr "Updated") 18 nil)
                      (list (yeah-tr "Status") 14 nil)))
        (model (seq-some (lambda (session)
                           (not (string-empty-p
                                 (format "%s" (or (plist-get session :model) "")))))
                         sessions))
        (placement (seq-some (lambda (session)
                               (not (string-empty-p
                                     (format "%s" (or (plist-get session :placement) "")))))
                               sessions)))
    (vconcat base
             (when model (vector (list (yeah-tr "Model") 20 nil)))
             (when placement (vector (list (yeah-tr "Placement") 12 nil))))))

(define-derived-mode yeah-session-list-mode tabulated-list-mode "Yeah-Sessions"
  "List the sessions of one Yeah project."
  (setq-local mode-line-format (yeah-mode-line-plain "sessions"))
  (setq-local tabulated-list-padding 1)
  (yeah-faces-adopt))

(defun yeah-session-list--populate (sessions)
  "Fill the current list buffer with SESSIONS.
The list never keeps the stale shape of the last read: the columns
and the entries are rebuilt, and the empty state names the root it
searched when the project holds no sessions yet."
  (let ((inhibit-read-only t))
    (erase-buffer)
    (setq tabulated-list-format (yeah-session-list--format sessions)
          tabulated-list-entries (mapcar #'yeah-session-list--entry sessions))
    (tabulated-list-init-header)
    (tabulated-list-print t)
    (when (null sessions)
      (goto-char (point-max))
      (insert (propertize
               (format "\nNo Yeah sessions under %s -- g refreshes when one exists.\n"
                       (file-truename yeah-session-list--root))
               'face 'yeah-faces-metadata)))))

(defun yeah-session-list-refresh ()
  "Re-read the session index of this list's project.
The empty state promises `g refreshes'; this command is the promise
kept."
  (interactive)
  (unless (derived-mode-p 'yeah-session-list-mode)
    (user-error (yeah-tr "Not in a Yeah session list")))
  (yeah-session-list--populate
   (yeah-sessions-index-light yeah-session-list--root)))

;;;###autoload
(defun yeah-session-list-open (root &optional on-open)
  "Open the session list for ROOT.
ROOT is the project root: its sessions live under ROOT/sessions.
ON-OPEN is called with the id of a selected session."
  (unless (stringp root)
    (signal 'user-error (list "yeah-session-list-open: ROOT must be a string")))
  (let* ((buffer (get-buffer-create "*Yeah Sessions*"))
         (sessions (yeah-sessions-index-light root)))
    (with-current-buffer buffer
      (yeah-session-list-mode)
      (setq yeah-session-list--root (file-truename (directory-file-name root))
            yeah-session-list--open on-open)
      (yeah-session-list--populate sessions))
    (yeah-layout-show buffer t)
    buffer))

(provide 'yeah-session-list)
;;; yeah-session-list.el ends here
