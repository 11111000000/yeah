;;; check-the-opened-agent-shows-the-sidebar-and-the-composer.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The walk of 2026-12-21 on the phone: a tap on «Открыть агента»
;; opened one pane and stranded the rest -- no session list, no input
;; field, the cursor nowhere a word could go.  The open of an agent is
;; a whole screen: the sidebar lists the sessions in its side window,
;; the transcript of the current session shows in the main window, the
;; composer shows in the bottom window, and the selected window -- the
;; cursor the phone's keyboard follows -- is the composer's.

;; The check walks the real road: a resumed session on disk (a journal
;; with a person message), the two switches the phone sets, and the
;; open of `yeah-product'.  The verdict: all three surfaces are live
;; and the cursor is in the input.  The control bites by construction:
;; the sed that deletes the sidebar call from the open road leaves the
;; open without its navigation, and the check fails by its own
;; assertion.

;; Exit codes: 0 -- the opened agent is a whole screen; 1 -- it is not.

;;; Code:

(require 'cl-lib)
(require 'json)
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
                             (cons "timestamp" "2026-12-21T09:00:00+0000")
                             (cons "cwd" root))))
              (format "%s\n"
                      (json-encode
                       (list (cons "type" "user-message")
                             (cons "id" 1)
                             (cons "schema_version" 1)
                             (cons "session_id" id)
                             (cons "timestamp" "2026-12-21T09:00:10+0000")
                             (cons "payload" "Открой меня как агент и дай ввод"))))))))

(let* ((root (make-temp-file "yeah-agent-open-" t))
       (id "agent-open-check")
       (buffer nil)
       (yeah-product-sidebar-on-open t)
       (yeah-product-compose-on-open-always t))
  (yeah-check--reset-frame)
  (unwind-protect
      (progn
        ;; a resumed session: the journal carries a person message
        (yeah-check--write-resumed-session root id)
        ;; the open of the agent, the road the phone's button runs
        (setq buffer (yeah-product-open root nil nil nil nil nil nil id))
        ;; the sidebar lists the sessions in its side window
        (let ((sidebar (get-buffer "*Yeah Sidebar*"))
              (sidebar-window (get-buffer-window "*Yeah Sidebar*")))
          (unless (buffer-live-p sidebar)
            (push "the open left no sidebar buffer" yeah-check--failures))
          (unless (window-live-p sidebar-window)
            (push "the open left no sidebar window" yeah-check--failures))
          (when (and (buffer-live-p sidebar) (window-live-p sidebar-window))
            (unless (eq (window-buffer sidebar-window) sidebar)
              (push "the sidebar window shows another buffer"
                    yeah-check--failures))
            (with-current-buffer sidebar
              (unless (derived-mode-p 'yeah-sidebar-mode)
                (push "the sidebar buffer is not the sidebar"
                      yeah-check--failures))
              ;; `text-property-any' compares with `eq': two strings
              ;; of one content are not the same object, so the scan
              ;; walks the runs of the property with `equal'.
              (let ((found nil)
                    (pos (point-min)))
                (while (< pos (point-max))
                  (when (equal (get-text-property pos 'yeah-sidebar--id) id)
                    (setq found t))
                  (setq pos (next-single-property-change
                             pos 'yeah-sidebar--id nil (point-max))))
                (unless found
                  (push "the sidebar does not list the opened session"
                        yeah-check--failures))))))
        ;; the transcript of the current session is in the main window
        (let ((main (yeah-layout--main-window)))
          (unless (and main (eq (window-buffer main) buffer))
            (push "the transcript is not in the main window"
                  yeah-check--failures)))
        ;; the composer is live in the bottom window, and the cursor
        ;; -- the window the phone's keyboard follows -- is in it
        (let ((composer (yeah-layout-composer-window)))
          (unless (window-live-p composer)
            (push "the open left no composer window" yeah-check--failures))
          (when (window-live-p composer)
            (unless (equal (buffer-name (window-buffer composer))
                           (format "*Yeah Compose: %s*" id))
              (push (format "the composer of the session is missing: %S"
                            (buffer-name (window-buffer composer)))
                    yeah-check--failures))
            (with-current-buffer (window-buffer composer)
              (unless (derived-mode-p 'yeah-compose-mode)
                (push "the composer window is not a composer"
                      yeah-check--failures))))
          (unless (eq (selected-window) composer)
            (push "the cursor is not in the composer" yeah-check--failures))))
    ;; cleanup: the buffers the open made, then the frame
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
  (message "agent-open: %s" failure))
(if yeah-check--failures
    (kill-emacs 1)
  (kill-emacs 0))

;;; check-the-opened-agent-shows-the-sidebar-and-the-composer.el ends here
