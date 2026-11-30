;;; check-the-compaction-carries-the-fold.el --- the compaction asks about the fold -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The compaction asked the model to summarize the whole journal of the run,
;; printed as Elisp.  That text is long, unreadable and it hides the shape
;; of the work in the noise of the printed records; the model that reads it
;; summarizes the noise.
;;
;; The compaction asks about the fold instead: every record is printed, and a
;; long payload is folded -- the summarizer reads the beginning and the end
;; of the result and is told how much of it it does not see.  The fold is a
;; layer over the journal and not over it: the journal keeps the whole
;; payload.
;;
;; The model here is a FAKE: a transport that keeps the prompt and answers
;; with a summary.  No network is touched.
;;
;; Exit codes: 0 -- the compaction carries the fold; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-compact)
(require 'yeah-context)
(require 'yeah-events)
(require 'yeah-session)

(defconst yeah-check--head "the head of the result of the tool"
  "The text at the beginning of the result of the tool.")

(defconst yeah-check--tail "the end of the result of the tool"
  "The text at the end of the result of the tool.")

(defconst yeah-check--filler-count 2000
  "How many characters of the filler the result of the tool holds.")

(defconst yeah-check--argument-count 2000
  "How many characters of the filler the arguments of the call hold.
The arguments of a call carry what the call writes: the content of a file
is an argument, and an argument that travels whole is a context that the
model reads and cannot use.")

(defconst yeah-check--filler-limit 700
  "How many characters of the filler the prompt may carry.
The fold keeps the beginning and the end of the result and leaves the middle
out, so the prompt carries a part of the filler and not the whole of it.")

(defun yeah-check--long-payload ()
  "Return a result that is longer than the limit of the fold."
  (concat yeah-check--head "\n"
          (make-string yeah-check--filler-count ?x) "\n"
          yeah-check--tail))

(defun yeah-check--filler (text &optional char)
  "Return how many characters of the filler TEXT carries.
CHAR is the character of the filler; the result of a tool and the arguments
of a call are two different fillers."
  (setq char (char-to-string (or char ?x)))
  (let ((count 0))
    (while (string-match (regexp-quote char) text)
      (setq count (1+ count)
            text (substring text (1+ (match-beginning 0)))))
    count))

(defun yeah-check--transport (prompts)
  "Return a transport that keeps every prompt and answers with a summary.
PROMPTS is a cell that holds the prompts of the requests."
  (lambda (prompt callback)
    (setcdr prompts (cons prompt (cdr prompts)))
    (funcall callback "the summary of the work so far")))

(defun yeah-check--target (session)
  "Return the number of characters at which the cut of SESSION falls after the long record.
The compaction summarizes the records before the cut, and the cut falls where
the length of the journal crosses the target.
The length of a record is the length it has on the road to the model: the
target is counted with the same measure the cut uses."
  (let* ((records (yeah-session-records session))
         (printed (mapcar (lambda (record)
                            (length (yeah-context-record-text record)))
                          records)))
    (+ (nth 0 printed) (nth 1 printed) (nth 2 printed) 1)))

(defun yeah-check--run ()
  "Compact a session whose journal holds a long result, and return what happened.
The result is a plist with :prompt, the prompt of the compaction, :raw, the
journal printed as Elisp, and :records, the records of the journal."
  (let* ((root (make-temp-file "yeah-compact-fold" t))
         (session (yeah-session-open "compact" root))
         (prompts (cons nil nil)))
    (yeah-events-write session "tool-request"
                       :tool "write"
                       :args (list "/tmp/the-file"
                                   (make-string yeah-check--argument-count ?y)))
    (yeah-events-write session "tool-end"
                       :tool "bash" :ok t
                       :payload (yeah-check--long-payload))
    (yeah-events-write session "user-message" :payload "the next step")
    (let* ((target (yeah-check--target session))
           (summary nil))
      (yeah-compact-run-async
       session target (yeah-check--transport prompts)
       (lambda (result _info) (setq summary (plist-get result :summary))))
      (let ((result (list :prompt (car (cdr prompts))
                           :raw (mapconcat (lambda (record) (format "%S" record))
                                           (yeah-session-records session)
                                           "\n")
                           :records (yeah-session-records session))))
        (ignore-errors (delete-directory root t t))
        result))))

(defun yeah-check--failures (result)
  "Return the ways in which the compaction of RESULT does not carry the fold."
  (let* ((prompt (plist-get result :prompt))
         (raw (plist-get result :raw))
         (failures nil))
    (unless (stringp prompt)
      (push "the compaction asked nothing" failures)
      (setq failures (nreverse failures))
      (return-from yeah-check--failures failures))
    (unless (string-match-p (regexp-quote yeah-check--head) prompt)
      (push "the prompt of the compaction does not carry the beginning of the result" failures))
    (unless (string-match-p (regexp-quote yeah-check--tail) prompt)
      (push "the prompt of the compaction does not carry the end of the result" failures))
    (unless (string-match-p "are not shown here" prompt)
      (push "the prompt of the compaction does not say how much of the result is not shown"
            failures))
    (let ((filler (yeah-check--filler prompt)))
      (when (> filler yeah-check--filler-limit)
        (push (format "the prompt of the compaction carries %d characters of the filler: the result was not folded"
                      filler)
              failures)))
    (let ((filler (yeah-check--filler prompt ?y)))
      (when (> filler yeah-check--filler-limit)
        (push (format "the prompt of the compaction carries %d characters of the filler of the arguments: the arguments were not folded"
                      filler)
              failures)))
    (unless (< (yeah-context-estimate-tokens prompt)
               (yeah-context-estimate-tokens raw))
      (push "the prompt of the compaction is not shorter than the journal printed as Elisp"
            failures))
    (unless (string-match-p (regexp-quote yeah-check--tail)
                            (format "%S" (plist-get result :records)))
      (push "the journal does not hold the whole result: the fold changed the journal"
            failures))
    failures))

(let* ((result (yeah-check--run))
       (failures (yeah-check--failures result)))
  (message "compaction: the prompt of the compaction is %d characters and %d tokens, the journal printed as Elisp is %d characters and %d tokens"
           (length (or (plist-get result :prompt) ""))
           (yeah-context-estimate-tokens (or (plist-get result :prompt) ""))
           (length (or (plist-get result :raw) ""))
           (yeah-context-estimate-tokens (or (plist-get result :raw) "")))
  (dolist (failure failures)
    (message "compaction: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-compaction-carries-the-fold.el ends here
