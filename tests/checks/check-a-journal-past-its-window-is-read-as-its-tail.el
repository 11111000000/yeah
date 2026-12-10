;;; check-a-journal-past-its-window-is-read-as-its-tail.el --- a big journal is read as its tail -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The journal is the tool of the self-analysis: the live sessions of
;; 2026-12-10 queried their own journals again and again.  A journal of
;; a long session grows, and the whole-file insert of the reader froze
;; the one thread the interface has -- the same freeze as the read
;; tool, on the file the model reads the most.
;;
;; Since wave i60 a journal past `yeah-journal-query-max-bytes' is
;; read as its tail: the journal is append-only, so the newest records
;; live at the end, the first partial line of the window is dropped,
;; and the answer carries a note that names the size and the window.
;;
;; Three things are checked here.
;;
;; 1. A query of a journal past the window answers with records from
;;    its tail and a note the model reads.
;; 2. A query of a journal under the window carries no window note.
;; 3. The count of a windowed journal counts only the records of the
;;    window -- the number is honest about what was read.
;;
;; Exit codes: 0 -- the tail holds; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-journal-query)
(require 'yeah-result)

(defun yeah-check--write-journal (path count)
  "Write COUNT note records to the JSONL journal at PATH."
  (with-temp-buffer
    (dotimes (i count)
      (insert (json-encode
               (list :type "note"
                     :id (1+ i)
                     :text (format "the note %d of the journal" (1+ i))))))
    (write-region (point-min) (point-max) path nil 'silent))
  path)

(defun yeah-check--result-note (result)
  "Return the metadata note of the tool RESULT."
  (plist-get (plist-get result :metadata) :note))

(let ((failures nil))
  ;; A journal past the window is read as its tail.
  (let* ((root (make-temp-file "yeah-journal-window" t))
         (journal (yeah-check--write-journal
                   (expand-file-name "session.jsonl" root) 300))
         (result nil)
         (metadata nil))
    (let ((yeah-journal-query-max-bytes 2000))
      (condition-case err
          (setq result (yeah-journal-query-tool journal "note" "count")
                metadata (plist-get result :metadata))
        (error
         (push (format "the query of a journal past the window crashed: %S"
                       (cdr err))
               failures))))
    (unless (and result (eq t (plist-get result :ok)))
      (push "the query of a journal past the window did not answer ok" failures))
    (unless (and metadata (eq t (plist-get metadata :windowed)))
      (push "the metadata does not name the read as windowed" failures))
    (unless (and (stringp (yeah-check--result-note result))
                 (string-match-p "windowed read" (yeah-check--result-note result))
                 (string-match-p "last" (yeah-check--result-note result)))
      (push "the note the model reads does not name the window and the tail" failures))
    (unless (and metadata (< (plist-get metadata :count) 300))
      (push "the count counted every record despite the window" failures))
    (ignore-errors (delete-directory root t)))
  ;; A journal under the window carries no window note.
  (let* ((root (make-temp-file "yeah-journal-small" t))
         (journal (yeah-check--write-journal
                   (expand-file-name "session.jsonl" root) 20))
         (result nil))
    (let ((yeah-journal-query-max-bytes 100000))
      (condition-case err
          (setq result (yeah-journal-query-tool journal "note" "count"))
        (error
         (push (format "the query of a small journal crashed: %S" (cdr err))
               failures))))
    (unless (and result (eq t (plist-get result :ok)))
      (push "the query of a small journal did not answer ok" failures))
    (when (and (plist-get result :metadata)
               (plist-get (plist-get result :metadata) :windowed))
      (push "the query of a small journal says it was windowed" failures))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "journal-window: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-journal-past-its-window-is-read-as-its-tail.el ends here
