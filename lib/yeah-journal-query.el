;;; yeah-journal-query.el --- the journal answers questions by fields -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A session asks about its own journal -- how many calls it made, what
;; the provider reported, which calls were refused -- and until this
;; tool the answer was a python one-liner in bash.  The live sessions
;; of 2026-12-03 spent their analysis on ad-hoc code: the review of
;; session-14 counted five failed iterations of KeyError and
;; AttributeError before a count came out, and the count was taken by
;; words, which lied -- 18 matches of "error" and every one of them a
;; word in the read text, not an event.
;;
;; The journal has a schema (`lib/yeah-events.el') and Emacs has a JSON
;; reader.  This tool reads the journal by the fields of the schema and
;; answers: the counts of the records by type, the usage the provider
;; reported, the calls the permission system denied, the records of one
;; type.  No shell, no ad-hoc code.
;;
;; The tool does not write: the journal is append-only, and this module
;; is one of its readers.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-result)
(require 'yeah-session)

(defconst yeah-journal-query--records-limit 10
  "How many records the mode `records' returns at most.")

(defconst yeah-journal-query--record-chars 500
  "How many characters of one record the mode `records' shows.")

(defun yeah-journal-query--default-path ()
  "Return the path of the journal of the running session, or nil.
A call outside a run has no session: the caller names a path."
  (let ((session (yeah-session-current)))
    (when session
      (plist-get session :path))))

(defun yeah-journal-query--records (path)
  "Return the records of the JSONL journal at PATH.
A line that is not an object is skipped: the reader of a journal is
not the writer of it, and a foreign line must not end the answer."
  (let ((records nil))
    (with-temp-buffer
      (insert-file-contents path)
      (goto-char (point-min))
      (while (not (eobp))
        (let ((line (buffer-substring-no-properties
                     (line-beginning-position) (line-end-position))))
          (when (> (length line) 0)
            (condition-case nil
                (let ((parsed (json-parse-string line
                                                 :object-type 'plist
                                                 :array-type 'list
                                                 :null-object nil
                                                 :false-object :false)))
                  (when (and (listp parsed) (plist-get parsed :type))
                    (push parsed records)))
              (error nil)))
          (forward-line 1))))
    (nreverse records)))

(defun yeah-journal-query--usage-sum (records)
  "Return the usage plist the RECORDS report.
The records of type `usage' carry the tokens of one request; the sums
are the answer to what the session cost."
  (let ((input 0) (output 0) (cached 0) (requests 0))
    (dolist (record records)
      (when (equal (plist-get record :type) "usage")
        (cl-incf requests)
        (cl-incf input (or (plist-get record :input) 0))
        (cl-incf output (or (plist-get record :output) 0))
        (cl-incf cached (or (plist-get record :cached) 0))))
    (list :requests requests :input input :output output :cached cached)))

(defun yeah-journal-query--counts (records)
  "Return the alist of the counts of the RECORDS by their type."
  (let ((counts nil))
    (dolist (record records)
      (let* ((type (plist-get record :type))
             (entry (assoc type counts)))
        (if entry
            (setcdr entry (1+ (cdr entry)))
          (push (cons type 1) counts))))
    (nreverse counts)))

(defun yeah-journal-query--counts-plist (records)
  "Return the plist of the counts of the RECORDS by their type.
The keys are keywords built from the type names, so the counts travel
as a JSON object and not as an array of printed conses."
  (let ((plist nil))
    (dolist (entry (yeah-journal-query--counts records))
      (setq plist (plist-put plist
                             (intern (concat ":" (car entry)))
                             (cdr entry))))
    plist))

(defun yeah-journal-query--denied (records)
  "Return how many decisions of the RECORDS denied a call."
  (let ((denied 0))
    (dolist (record records)
      (when (and (equal (plist-get record :type) "permission-decision")
                 (equal (plist-get record :effect) "deny"))
        (cl-incf denied)))
    denied))

(defun yeah-journal-query--summary-text (path records)
  "Return the text that answers the summary about PATH and RECORDS."
  (let* ((counts (yeah-journal-query--counts records))
         (usage (yeah-journal-query--usage-sum records))
         (denied (yeah-journal-query--denied records))
         (types (mapconcat
                 (lambda (entry)
                   (format "%s %d" (car entry) (cdr entry)))
                 counts ", ")))
    (format "Journal %s: %d records.  By type: %s.  Usage: %d requests, %d tokens in, %d out, %d cached.  Permission decisions that denied a call: %d."
            path (length records) types
            (plist-get usage :requests)
            (plist-get usage :input)
            (plist-get usage :output)
            (plist-get usage :cached)
            denied)))

(defun yeah-journal-query-tool (&optional path type mode last)
  "Answer a question about the journal at PATH by the fields of its schema.
TYPE filters the records by their `type'.  MODE is `summary' by
default, `count' for the number of the records TYPE names, or
`records' for the last LAST records of TYPE, bounded.  The tool reads
and never writes: the journal is append-only.  A path that is empty or
not a string is \"not given\": the model of the evening of 2026-12-03
sent \"\" in the meaning of \"the session I live in\" and was told that
no session was running, which was false."
  (let* ((given (and (stringp path) (> (length path) 0) path))
         (path (or given (yeah-journal-query--default-path))))
    (unless (and (stringp path) (> (length path) 0))
      (signal 'user-error
              (list "journal-query: no path was given and no session is running")))
    (unless (file-exists-p path)
      (signal 'user-error
              (list (format "journal-query: the journal does not exist: %s" path))))
    (let* ((all (yeah-journal-query--records path))
           (records (if type
                        (cl-remove-if-not
                         (lambda (record)
                           (equal (plist-get record :type) type))
                         all)
                      all))
           (mode (or mode "summary")))
      (pcase mode
        ("count"
         (yeah-result-ok
          (format "%d records of type %s in %s" (length records) type path)
          (list :count (length records) :type type :path path)))
        ("records"
         (let* ((bounded (let ((n (or last
                                      yeah-journal-query--records-limit)))
                           (if (and (numberp n) (> n 0))
                               (min n yeah-journal-query--records-limit)
                             yeah-journal-query--records-limit)))
               (picked (last records (min (length records) bounded)))
               (text (mapconcat
                      (lambda (record)
                        ;; `json-serialize' answers with the bytes of
                        ;; UTF-8 in a unibyte string.  The live session of
                        ;; 2026-12-04 read its own journal and saw U+FFFD
                        ;; where its Russian words were: the bytes went to
                        ;; the model as if they were characters, and the
                        ;; bound of the record cut them as bytes.  The
                        ;; words are decoded here, and the bound cuts
                        ;; characters.
                        (let ((line (decode-coding-string
                                     (json-serialize
                                      (yeah-result-json-safe record))
                                     'utf-8)))
                          (substring line 0 (min (length line)
                                                 yeah-journal-query--record-chars))))
                      picked "\n")))
           (yeah-result-ok
            (if (> (length records) (length picked))
                (format "%d of %d records of type %s (the last ones):\n%s"
                        (length picked) (length records) type text)
              (format "%d records of type %s:\n%s"
                      (length picked) type text))
            (list :count (length picked) :total (length records)))))
        (_
         (yeah-result-ok
          (yeah-journal-query--summary-text path all)
          (list :records (length all)
                :counts (yeah-journal-query--counts-plist all)
                :usage (yeah-journal-query--usage-sum all)
                :denied (yeah-journal-query--denied all))))))))

(defun yeah-journal-query-tools ()
  "Return the tool specifications of the journal query."
  (list
   (list :name "journal-query"
         :description
         "Ask a question about a session journal (append-only JSONL) and answer by the fields of its schema, not by searching words. Modes: summary (counts by type, usage totals, denied decisions), count (the number of records of one type), records (the last records of one type). Without a path, the journal of the running session is read."
         :input (list (list :name "path" :type 'string :optional t)
                      (list :name "type" :type 'string :optional t)
                      (list :name "mode" :type 'string :optional t)
                      (list :name "last" :type 'number :optional t))
         :kind "read"
         :risk "read"
         :handler #'yeah-journal-query-tool)))

(provide 'yeah-journal-query)
;;; yeah-journal-query.el ends here
