;;; check-the-compaction-makes-the-context-smaller.el --- canary for the compaction -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A live run of the 30th of November 2026 compacted the context of the run
;; twenty-one times in a row, and every compaction cut the journal at the
;; same record (182).  The cut was taken over the whole journal and not over
;; the projection, so the second compaction summarized the same prefix again
;; and the context of the run grew with every round: the run spent 163 051
;; tokens, the provider stopped answering the request of the summary, and
;; the run died without an answer.
;;
;; The check plays that shape with a fake summarizer and asserts three
;; things:
;;
;; 1. the cut of the second compaction falls deeper than the cut of the
;;    first one (the cut is taken over the projection, and the projection is
;;    shorter after a compaction);
;; 2. the projection of the session is smaller after a compaction than it
;;    was before the compaction;
;; 3. the context of the run does not grow from one compaction to the next.
;;
;; The verdict is decided by construction: the control of the claim takes
;; the projection away -- the cut is taken over the whole journal -- and the
;; check then fails by its own assertion, because the cut falls at the same
;; place every time and the context grows.
;;
;; Exit codes: 0 -- the compaction makes the context smaller; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-session)
(require 'yeah-compact)
(require 'yeah-context)

(defconst yeah-check--target 20000
  "The number of characters at which the compaction cuts the projection.")

(defconst yeah-check--records 100
  "How many results of tools the run holds.")

(defun yeah-check--session ()
  "Return a session whose projection crosses the target of the compaction."
  (let* ((root (make-temp-file "yeah-compact-smaller" t))
         (session (yeah-session-open "smaller" root)))
    (dotimes (i yeah-check--records)
      (yeah-session-append
       session (list :type "tool-end" :tool "bash" :ok t
                      :payload (make-string 1000 ?x))))
    session))

(defun yeah-check--compact (session)
  "Compact SESSION with a summarizer that answers at once.
Return a plist with :cut (the cut of the compaction), :projection (the
number of the records of the projection) and :context (the tokens of the
context of the run)."
  (let ((result (yeah-compact-run
                 session yeah-check--target
                 (lambda (records) "the summary of the work so far"))))
    (list :cut (plist-get result :cut-point)
          :projection (length (yeah-session-project session))
          :context (yeah-context-size (yeah-context-project session)))))

(let* ((session (yeah-check--session))
       (before (list :projection (length (yeah-session-project session))
                     :context (yeah-context-size (yeah-context-project session))))
       (first (yeah-check--compact session))
       (second (yeah-check--compact session))
       (failures nil))
  (unless (plist-get first :cut)
    (push "the first compaction cut nothing: the session does not cross the target"
          failures))
  (unless (plist-get second :cut)
    (push "the second compaction cut nothing: the context of the run still crosses the target"
          failures))
  ;; 1. The cut falls deeper: the second cut is not the first cut again.
  (when (and (plist-get first :cut) (plist-get second :cut))
    (unless (> (plist-get second :cut) (plist-get first :cut))
      (push (format "the cut of the second compaction is %S and not deeper than the cut %S of the first one: the cut falls at the same place every time"
                     (plist-get second :cut) (plist-get first :cut))
            failures)))
  ;; 2. The projection is smaller after a compaction than before it.
  (unless (< (plist-get second :projection) (plist-get before :projection))
    (push (format "the projection holds %d records after the compactions and %d before them: the compaction did not make it smaller"
                   (plist-get second :projection) (plist-get before :projection))
          failures))
  ;; 3. The context of the run does not grow from one compaction to the next.
  (unless (< (plist-get second :context) (plist-get first :context))
    (push (format "the context of the run grew from %d tokens to %d: the compaction did not make it smaller"
                   (plist-get first :context) (plist-get second :context))
          failures))
  (dolist (failure failures)
    (message "compaction-smaller: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-compaction-makes-the-context-smaller.el ends here
