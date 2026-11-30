;;; yeah-compact.el --- compaction over the session journal -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; Compaction appends a summary record; source events are never deleted.
;; `yeah-compact-run-async' is the production API: the summary arrives through
;; a callback and only a complete nonblank answer is committed.  The older
;; `yeah-compact-run' remains useful with synchronous test summarizers.

;;; Code:

(require 'cl-lib)
(require 'yeah-session)
(require 'yeah-context)

(defgroup yeah-compact nil
  "Yeah compaction over the append-only session journal."
  :group 'yeah)

(defun yeah-compact--render-record (record)
  "Return RECORD as the summarizer reads it.
A long payload is folded: the summarizer reads the beginning and the end of
it, and it is told how much of it it does not see.  The fold is a layer over
the journal and not over it: the journal keeps the whole payload, and the
record that is folded here is a copy of it."
  (yeah-context-record-text record))

(defun yeah-compact--render (records)
  "Return the text of RECORDS for the summarizer.
Every record is printed, and a long payload is folded: the model that
summarizes the work reads the beginning and the end of every result and is
told how much of it it does not see.  The whole journal printed as Elisp is
not what the summarizer reads: that text is long, unreadable and it hides
the shape of the work in the noise of the printed records."
  (mapconcat (lambda (record)
                (yeah-context-record-text record))
              records "\n"))

(defun yeah-compact--cut-of (records target-chars)
  "Return the id of the record at which RECORDS cross TARGET-CHARS.
The id is nil when RECORDS fit into the target.

The length of a record is the length it has on the road to the model: the
measure of the context and the cut of a compaction speak of the same text."
  (let ((running 0)
        (cut nil)
        (rest records))
    (while (and rest (null cut))
      (let ((record (car rest)))
        (setq running (+ running (length (yeah-context-record-text record))))
        (if (> running target-chars)
            (setq cut (plist-get record :id))
          (setq rest (cdr rest)))))
    cut))

(defun yeah-compact-cut-point (session target-chars)
  "Return the first record id whose cumulative printed length crosses TARGET-CHARS.
Return nil when SESSION fits the target.  TARGET-CHARS must be nonnegative."
  (unless (and (consp session) (plist-get session :records))
    (signal 'user-error (list (format "yeah-compact-cut-point: not a session %S"
                                      session))))
  (unless (and (integerp target-chars) (>= target-chars 0))
    (signal 'user-error
            (list (format "yeah-compact-cut-point: invalid target %S"
                          target-chars))))
  (yeah-compact--cut-of (yeah-session-project session) target-chars))

(defun yeah-compact--records-before (records cut-point)
  "Return the records of RECORDS that come before the record CUT-POINT."
  (let ((before nil)
        (rest records))
    (while (and rest (not (equal (plist-get (car rest) :id) cut-point)))
      (push (car rest) before)
      (setq rest (cdr rest)))
    (nreverse before)))

(defun yeah-compact--before (session cut-point)
  "Return the records of the projection of SESSION before CUT-POINT.
The projection is the compacted view of the session: the records before the
cut of the projection are summarized, and the summary that the projection
starts with is one of them -- the work that is already summarized is carried
into the new summary and not forgotten.

The cut is taken over the projection and not over the whole journal: a cut
over the whole journal falls at the same place every time, and a compaction
that cuts the same place again does not make the context smaller."
  (yeah-compact--records-before (yeah-session-project session) cut-point))

(defun yeah-compact-summarize (session cut-point &optional summarizer)
  "Summarize SESSION records before CUT-POINT with SUMMARIZER.
The default summarizer is the nonblocking-when-possible compatibility wrapper
around `yeah-context-summarize'.  Use `yeah-compact-run-async' for gptel."
  (unless (integerp cut-point)
    (signal 'user-error (list "yeah-compact-summarize: invalid cut-point")))
  (let ((summarizer (or summarizer
                        (lambda (records)
                          (yeah-context-summarize
                           (yeah-compact--render records))))))
    (funcall summarizer (yeah-compact--before session cut-point))))

(defun yeah-compact--result (session cut summary &optional error)
  "Return a compaction result for SESSION, CUT, SUMMARY and optional ERROR."
  (list :cut-point cut
        :summary summary
        :error error
        :projection-count (length (yeah-session-project session))))

(defun yeah-compact-run (session target-chars &optional summarizer)
  "Compact SESSION synchronously when SUMMARIZER answers immediately.
This function never pumps the event loop.  If no SUMMARIZER is supplied and
the model responds asynchronously, it signals `user-error'; use
`yeah-compact-run-async' in production."
  (let ((cut (yeah-compact-cut-point session target-chars)))
    (if (null cut)
        (yeah-compact--result session nil nil)
      (let ((summary (yeah-compact-summarize session cut summarizer)))
        (unless (and (stringp summary) (not (string-blank-p summary)))
          (signal 'user-error
                  (list "yeah-compact-run: summary is empty or asynchronous")))
        (yeah-session-record-compaction
         session (list :cut-point cut :summary summary))
        (yeah-compact--result session cut summary)))))

(defun yeah-compact-run-async (session target-chars transport callback
                                        &optional live-p)
  "Compact SESSION with TRANSPORT and deliver the outcome to CALLBACK.
TRANSPORT may be nil to use gptel or the configured test transport.  CALLBACK
receives (RESULT INFO).  A failed or blank summary leaves the journal unchanged
and produces a result with an :error field; no empty summary is committed.
When optional LIVE-P is non-nil, it is called before committing and can cancel
late compaction without modifying the journal.

The outcome is delivered once: a request that the provider answers twice does
not compact the context twice, and the run is not continued twice."
  (unless (functionp callback)
    (signal 'user-error (list "yeah-compact-run-async: invalid callback")))
  (let ((cut (yeah-compact-cut-point session target-chars)))
    (if (null cut)
        (funcall callback (yeah-compact--result session nil nil) nil)
      (let ((delivered nil))
        (yeah-context-summarize-async
         (yeah-compact--render (yeah-compact--before session cut))
         transport
         (lambda (summary info)
           (when (not delivered)
             (setq delivered t)
             (cond
              ((and live-p (not (funcall live-p)))
               (funcall callback
                        (yeah-compact--result session cut nil "cancelled")
                        info))
              ((not summary)
               (funcall callback
                        (yeah-compact--result
                         session cut nil
                         (format "compaction failed: %S" info))
                        info))
              (t
               (yeah-session-record-compaction
                session (list :cut-point cut :summary summary))
               (funcall callback
                        (yeah-compact--result session cut summary)
                        info))))))))))

(defun yeah-compact-projection-length (session)
  "Return the number of records in SESSION's current projection."
  (length (yeah-session-project session)))

(provide 'yeah-compact)
;;; yeah-compact.el ends here
