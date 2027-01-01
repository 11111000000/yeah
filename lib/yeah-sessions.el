;;; yeah-sessions.el --- the sessions of a project -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A log of a run is a file.  A project has many of them, and a person
;; needs three things about them: which ones there are, what any of them
;; cost, and what happens when a run is continued from a point other than
;; the end.
;;
;; The tree is the honest answer to the third.  A session is not a line
;; but a path: to continue from an earlier point is to take the path that
;; ends there and to let the rest of the line be the path that was
;; abandoned.  Nothing is deleted — the abandoned path is still in the log
;; — and the branch is what the next appends build on.

;;; Code:

(require 'cl-lib)
(require 'yeah-session)
(require 'yeah-ui)

(defun yeah-sessions--records-of (file)
  "Return the records of the log FILE.
A line that does not parse -- a record the phone died in the middle
of writing -- is skipped, so one torn tail cannot take the session
or the whole index down."
  (with-temp-buffer
    (insert-file-contents file)
    (let ((records nil))
      (dolist (line (split-string (buffer-string) "\n" t))
        (let ((record (condition-case nil
                          (json-parse-string line :object-type 'plist)
                        (error nil))))
          (when record
            (push record records))))
      (nreverse records))))

(defun yeah-sessions--cost-from-usage (usage)
  "Return the session cost corresponding to view USAGE.
Reported values remain nil when the provider supplied none.  :total is the
legacy aggregate of the values that are known plus the separate estimate."
  (let ((input (plist-get usage :input))
        (output (plist-get usage :output))
        (reported-p (plist-get usage :reported-p))
        (estimated (plist-get usage :estimated)))
    (list :reported-input input
          :reported-output output
          :reported-p reported-p
          :estimated estimated
          :total (when (or reported-p (and estimated (> estimated 0)))
                   (+ (or input 0) (or output 0) (or estimated 0))))))

(defun yeah-sessions-cost (records)
  "Return what the run RECORDS cost.
:reported-input and :reported-output contain only provider-reported totals and
are nil when unknown.  :reported-p records whether either value was reported.
:estimated is a separate record-text estimate.  The legacy :total key combines
known values and the estimate; consumers that must distinguish evidence from a
heuristic use the other fields instead."
  (yeah-sessions--cost-from-usage (plist-get (yeah-ui-view records) :usage)))

(defun yeah-sessions-index (root)
  "Return the sessions under ROOT, ordered by session id.
Each entry preserves :id, :records and :cost, and adds :mtime (the file
modification time), :title, :last-status (the projected state), :model,
:placement and :profile.  :status aliases :last-status for session-list
callers.  This is a full-scan projection of the JSONL journals, not a derived
second source of truth."
  (let ((dir (expand-file-name "sessions" root))
        (result nil))
    (when (file-directory-p dir)
      (dolist (file (directory-files dir t "\\.jsonl\\'"))
        (let* ((id (file-name-base file))
               (records (condition-case nil
                            (yeah-sessions--records-of file)
                          (error nil)))
               (view (and records (yeah-ui-view records)))
               (session (plist-get view :session))
               (state (plist-get (plist-get view :status) :state))
               (cost (yeah-sessions--cost-from-usage (plist-get view :usage)))
               (mtime (file-attribute-modification-time (file-attributes file))))
          (push (list :id id
                      :records (length records)
                      :cost cost
                      :mtime mtime
                      :title (plist-get session :title)
                      :last-status state
                      :status state
                      :model (plist-get session :model)
                      :placement (plist-get session :placement)
                      :profile (plist-get session :profile))
                result))))
    (sort result (lambda (a b) (string< (plist-get a :id) (plist-get b :id))))))

(defconst yeah-sessions-light-window-bytes 4096
  "How many bytes of a journal's head and tail the light index reads.
The session list needs the header, the title and the last state, not
the whole journal: a constant few kilobytes per session keep one
sidebar refresh cheap whatever the journals weigh.")

(defconst yeah-sessions-light-state-by-type
  '(("user-message" . running)
    ("turn-start" . running)
    ("reasoning" . running)
    ("activity" . running)
    ("tool-request" . running)
    ("tool-end" . running)
    ("compaction" . running)
    ("pruning" . running)
    ("steering" . running)
    ("nudge" . running)
    ("retry" . running)
    ("input-queued" . running)
    ("input-taken" . running)
    ("input-recovered" . running)
    ("permission-request" . awaiting-approval)
    ("assistant-message" . completed)
    ("finish" . completed)
    ("error" . failed))
  "The state the last complete line of each record type projects.
The table holds the types whose last record names one of the four
states the session list can show; a type outside the table -- the
bookkeeping of a turn, an orphan marker -- leaves the state nil,
because the line does not name one.")

(defun yeah-sessions--light-window (file beg end)
  "Return the bytes of FILE between the offsets BEG and END.
`insert-file-contents' reads only the asked window, so a journal of
any size costs the same few kilobytes here."
  (with-temp-buffer
    (insert-file-contents file nil beg end)
    (buffer-string)))

(defun yeah-sessions--light-record (line)
  "Return the record LINE carries, or nil when it does not parse."
  (condition-case nil
      (json-parse-string line :object-type 'plist)
    (error nil)))

(defun yeah-sessions--light-complete-lines (text)
  "Return the complete lines of TEXT.
The segment after the last newline is a torn window edge -- a record
the writer may still be writing -- and is not a complete line."
  (butlast (split-string text "\n")))

(defun yeah-sessions--light-header (text)
  "Return the session header the head window TEXT carries, or nil.
The header is the first readable line of the journal; a line that
does not parse -- a torn edge of the window -- is skipped, and a head
without a readable line answers nil, so the file is skipped whole."
  (let ((header nil)
        (lines (yeah-sessions--light-complete-lines text)))
    (while (and lines (null header))
      (setq header (yeah-sessions--light-record (pop lines))))
    header))

(defun yeah-sessions--light-title (header text)
  "Return the title the head window TEXT carries.
HEADER names the title when the writer knows it; otherwise the first
words of the person are the title, read the way the full projection
reads them: `yeah-ui--short-title' over the first user message of
the window -- or over the prompt of the first queued input, the road
an older journal carries the same words in."
  (or (plist-get header :title)
      (let ((title nil)
            (lines (yeah-sessions--light-complete-lines text)))
        (while (and lines (null title))
          (let* ((record (yeah-sessions--light-record (pop lines)))
                 (type (plist-get record :type)))
            (cond
             ((equal type "user-message")
              (setq title (yeah-ui--short-title
                           (plist-get record :payload))))
             ((and (member type '("input-queued" "input-taken"
                                  "input-recovered" "turn-start"))
                   (plist-get record :prompt))
              (setq title (yeah-ui--short-title
                           (plist-get record :prompt)))))))
        title)))

(defun yeah-sessions--light-state (text)
  "Return the state the tail window TEXT names, or nil.
The last complete line of the window is the last record the run
wrote.  A boundary line carries the state of the turn in its own
`:state'; the other types project through
`yeah-sessions-light-state-by-type'.  A line that names none of the
four states the list can show answers nil."
  (let* ((lines (yeah-sessions--light-complete-lines text))
         (record (and lines (yeah-sessions--light-record
                             (car (last lines)))))
         (type (and record (plist-get record :type))))
    (cond
     ((equal type "turn-end")
      (pcase (plist-get record :state)
        ("handed-off" 'running)
        ("completed" 'completed)
        ("failed" 'failed)
        (_ nil)))
     (t (cdr (assoc type yeah-sessions-light-state-by-type))))))

(defun yeah-sessions--light-metadata (header head)
  "Return the metadata the head window HEAD names, HEADER its first record.
:model comes from the first \"session-model\" record of the window --
the durable way a journal names the model of a session --
:placement and :profile from the header record when the writer knew
them there.  A field the window does not name stays nil, and the
walk stops at the first model it reads."
  (let ((model nil)
        (lines (yeah-sessions--light-complete-lines head)))
    (while (and lines (null model))
      (let ((record (yeah-sessions--light-record (pop lines))))
        (when (and (equal (plist-get record :type) "session-model")
                   (plist-get record :model))
          (setq model (plist-get record :model)))))
    (list :model model
          :placement (plist-get header :placement)
          :profile (plist-get header :profile))))

(defun yeah-sessions--light-entry (file)
  "Return the light index entry of the journal FILE, or nil.
The entry carries :id, :mtime, :title, :cwd and the state under
:last-status and its alias :status, and the metadata the head
window names -- :model from the journal's first \"session-model\"
record, :placement and :profile from its header record -- each nil
when the journal does not name it.  A file that cannot be read or
whose head carries no readable record answers nil and is skipped."
  (let* ((attrs (file-attributes file))
         (head (and attrs (yeah-sessions--light-window
                           file 0 yeah-sessions-light-window-bytes)))
         (header (and head (yeah-sessions--light-header head))))
    (when header
      (let* ((size (file-attribute-size attrs))
             (tail (yeah-sessions--light-window
                    file (max 0 (- size yeah-sessions-light-window-bytes))
                    size))
             (state (yeah-sessions--light-state tail))
             (metadata (yeah-sessions--light-metadata header head)))
        (list :id (file-name-base file)
              :mtime (file-attribute-modification-time attrs)
              :title (yeah-sessions--light-title header head)
              :cwd (plist-get header :cwd)
              :last-status state
              :status state
              :model (plist-get metadata :model)
              :placement (plist-get metadata :placement)
              :profile (plist-get metadata :profile))))))

(defun yeah-sessions-index-light (root)
  "Return the cheap index of the sessions under ROOT, ordered by id.
This is the index the session list pays for: each journal is read at
its head and its tail only, `yeah-sessions-light-window-bytes' of
each, and `yeah-ui-view' is never called, so one refresh costs a
constant few kilobytes per session whatever the journals weigh.
The state of an entry is the one its last complete line names --
running, awaiting-approval, completed or failed -- and nil when it
names none; the title is the header's own when it has one, else the
first words of the person in the head window.  An entry also
carries :model, :placement and :profile, read the same cheap way:
the model from the head window's first \"session-model\" record,
the placement and the profile from the header record, each nil
when the head does not name it -- the fields the session list
renders, carried without ever reading the whole journal.  A journal
whose head carries no readable record is skipped.  The full-scan
`yeah-sessions-index' stays the reader of the whole journal for the
callers that need the records."
  (let ((dir (expand-file-name "sessions" root))
        (result nil))
    (when (file-directory-p dir)
      (dolist (file (directory-files dir t "\\.jsonl\\'"))
        (let ((entry (condition-case nil
                         (yeah-sessions--light-entry file)
                       (error nil))))
          (when entry
            (push entry result)))))
    (sort result (lambda (a b) (string< (plist-get a :id) (plist-get b :id))))))

(defun yeah-sessions-branch (records at)
  "Return the branch of RECORDS that ends at the record AT.
AT is the identifier of a record.  The records after it are the path that
was abandoned: they are kept, and they are reported as the branch that
was left, so that nothing disappears and the choice is visible."
  (let ((path nil)
        (abandoned nil)
        (seen nil))
    (dolist (record records)
      (if seen
          (push record abandoned)
        (push record path))
      (when (and (null seen) (equal (plist-get record :id) at))
        (setq seen t)))
    (list :path (nreverse path)
          :abandoned (nreverse abandoned))))

(provide 'yeah-sessions)
;;; yeah-sessions.el ends here
