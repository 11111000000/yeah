;;; check-the-sidebar-index-is-cheap.el --- the session list reads kilobytes -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The verifier of the claim `the-sidebar-index-is-cheap': the sidebar
;; feeds its list from `yeah-sessions-index-light', which reads the
;; head and the tail of each journal -- never the whole file, never
;; `yeah-ui-view'.  Three fixture sessions carry the weight: one of
;; 8000 records that must stay cheap to list, one whose last line was
;; torn by a mid-write death, one whose header names the title
;; itself.  A file without a readable record is skipped whole.  The
;; light index lists all three inside one second, and the render is
;; watched with a `cl-letf' counter: `yeah-sidebar--render' must ask
;; the light index, not the full scan.
;;
;; Exit codes: 0 -- the list is cheap and is fed by the light index;
;; 1 -- it is not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-sessions)
(require 'yeah-sidebar)

(defvar check-cheap--failures nil
  "The failures this check found.")

(defun check-cheap--journal (file lines)
  "Write the fixture journal FILE from the lines LINES.
A plist of LINES is one record, serialized; a string of LINES is
inserted raw -- the torn tail of a mid-write death."
  (let ((coding-system-for-write 'utf-8-unix))
    (with-temp-file file
      (dolist (line lines)
        (if (stringp line)
            (insert line)
          (insert (json-serialize line) "\n"))))))

(defun check-cheap--entry (entries id)
  "Return the entry of ENTRIES whose :id is ID."
  (cl-find id entries :test 'equal :key (lambda (e) (plist-get e :id))))

(defun check-cheap--want (condition what)
  "Record the failure WHAT unless CONDITION holds."
  (unless condition
    (push what check-cheap--failures)))

(let* ((root (make-temp-file "yeah-cheap-" t))
       (dir (expand-file-name "sessions" root))
       (big (expand-file-name "session-big.jsonl" dir))
       (torn (expand-file-name "session-torn.jsonl" dir))
       (quiet (expand-file-name "session-quiet.jsonl" dir))
       (lines
        (cl-loop for n from 1 to 7998
                 collect (list :type "reasoning" :id n
                               :payload (format "тихий тик %d" n)))))
  (unwind-protect
      (progn
        (make-directory dir t)
        ;; One session of 8000 records: the weight the light index
        ;; must never lift.  The header carries no title, so the
        ;; title is the first words of the person, as the full
        ;; projection reads it; the last complete line is the answer.
        (check-cheap--journal
         big
         (append
          (list (list :type "header" :schema_version 1 :id 0
                      :session_id "session-big" :cwd root)
                (list :type "user-message" :id 1
                      :payload "восемь тысяч тиков"))
          lines
          (list (list :type "assistant-message" :id 8000
                      :payload "готово"))))
        ;; One session the phone killed mid-write: the last line of
        ;; the file is torn, the last complete line is the error.  The
        ;; question rides an input-queued record, the road an older
        ;; journal carries the person's first words in.
        (check-cheap--journal
         torn
         (list (list :type "header" :schema_version 1 :id 0
                     :session_id "session-torn" :cwd root)
               (list :type "input-queued" :id 1 :input_id "input-1"
                     :input_kind "ask" :prompt "ошибка потом")
               (list :type "error" :id 2 :payload "упало")
               "{\"type\":\"tool-call\", \"id\":3, \"arg"))
        ;; One session whose header names the title itself; the last
        ;; complete line is a permission the run still waits for.
        (check-cheap--journal
         quiet
         (list (list :type "header" :schema_version 1 :id 0
                     :session_id "session-quiet" :cwd root
                     :title "тихая сессия")
               (list :type "permission-request" :id 1
                     :action "edit" :resource "lib/yeah-sessions.el")))
        ;; A file without a readable record is not a session.
        (let ((coding-system-for-write 'utf-8-unix))
          (with-temp-file (expand-file-name "junk.jsonl" dir)
            (insert "это не json\n{{{ тоже нет\n")))
        (let* ((t0 (float-time))
               (entries (yeah-sessions-index-light root))
               (elapsed (- (float-time) t0))
               (big-entry (check-cheap--entry entries "session-big"))
               (torn-entry (check-cheap--entry entries "session-torn"))
               (quiet-entry (check-cheap--entry entries "session-quiet")))
          (check-cheap--want (= (length entries) 3)
                             (format "the light index did not list exactly the three sessions: %S"
                                     (mapcar (lambda (e) (plist-get e :id)) entries)))
          (check-cheap--want (and big-entry torn-entry quiet-entry)
                             "the light index lost a fixture session")
          (when big-entry
            (check-cheap--want (eq (plist-get big-entry :status) 'completed)
                               (format "the 8000-record session is not completed: %S" big-entry))
            (check-cheap--want (equal (plist-get big-entry :title)
                                      "восемь тысяч тиков")
                               (format "the 8000-record session lost the title of its first question: %S"
                                       big-entry)))
          (when torn-entry
            (check-cheap--want (eq (plist-get torn-entry :status) 'failed)
                               (format "the torn session is not failed: %S" torn-entry))
            (check-cheap--want (equal (plist-get torn-entry :title)
                                      "ошибка потом")
                               (format "the torn session lost its title: %S" torn-entry)))
          (when quiet-entry
            (check-cheap--want (eq (plist-get quiet-entry :status) 'awaiting-approval)
                               (format "the quiet session is not awaiting-approval: %S" quiet-entry))
            (check-cheap--want (equal (plist-get quiet-entry :title)
                                      "тихая сессия")
                               (format "the header's own title was not read: %S" quiet-entry))
            (check-cheap--want (equal (plist-get quiet-entry :cwd) root)
                               (format "the header's cwd was not read: %S" quiet-entry)))
          (check-cheap--want (< elapsed 1.0)
                             (format "the light index took %.3fs for three sessions" elapsed)))
        ;; The render must ask the light index: the counter rides a
        ;; `cl-letf' over the light index itself, so a render that
        ;; calls the full scan answers zero and the check fails.
        (let* ((calls 0)
               (buffer (get-buffer-create " *check-cheap-sidebar*"))
               (fake (list (list :id "session-fake"
                                 :title "подменная сессия"
                                 :status 'running
                                 :mtime (current-time)))))
          (with-current-buffer buffer
            (yeah-sidebar-mode)
            (setq yeah-sidebar--root (expand-file-name root))
            (setq yeah-sidebar--current nil))
          (cl-letf (((symbol-function 'yeah-sessions-index-light)
                     (lambda (_root)
                       (cl-incf calls)
                       fake)))
            (let ((count (yeah-sidebar--render buffer)))
              (check-cheap--want (= calls 1)
                                 (format "the render asked the light index %d times" calls))
              (check-cheap--want (= count 1)
                                 (format "the render counted %d sessions" count)))
            (with-current-buffer buffer
              (goto-char (point-min))
              (check-cheap--want (search-forward "подменная сессия" nil t)
                                 "the render did not draw what the light index fed it")))))
    (delete-directory root t)))
(if check-cheap--failures
    (progn
      (dolist (failure (nreverse check-cheap--failures))
        (message "cheap-index FAIL: %s" failure))
      (kill-emacs 1))
  (message "cheap-index: the session list is fed by the light index, cheaply")
  (kill-emacs 0))

;;; check-the-sidebar-index-is-cheap.el ends here
