;;; yeah-context.el --- context budgets and projections -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; Provider-reported usage and estimated context size are separate values.
;; Estimates are CJK-aware and calibrated against actual input usage when it
;; becomes available.  Pruning is a pure projection; recording it appends an
;; event and never rewrites source records.  Summarization has an asynchronous
;; API and never waits on the main event loop or commits an empty summary.

;;; Code:

(require 'cl-lib)
(require 'yeah-session)
(require 'yeah-events)
(require 'yeah-answer)

(defgroup yeah-context nil
  "Yeah context budgets and projections."
  :group 'yeah)

(defvar yeah-context--transport nil
  "Optional model transport used for summaries and deterministic tests.")

(defcustom yeah-context-default-budget 60000
  "Default estimated token budget before a run compacts its context."
  :type 'integer
  :group 'yeah-context)

(defconst yeah-context--default-budget 60000
  "Compatibility value for callers of the former budget constant.")

(defvar yeah-context-token-calibration 1.0
  "Multiplicative calibration for estimated tokens, learned from usage.")

(defconst yeah-context--summary-prompt
  "Summarize this conversation so another agent can continue it accurately.
Preserve the goal, constraints and preferences, progress, key decisions,
mistakes and dead ends, important files and technical details, open questions,
and concrete next steps.  For exploratory discussions preserve narrative flow
and explicit user instructions.  Return only the summary.\n\n%s"
  "Prompt used for model-written compaction summaries.")

(defconst yeah-context--cjk-regexp
  (concat "[" (string #x3000) "-" (string #x9fff)
          (string #xf900) "-" (string #xfaff)
          (string #xff00) "-" (string #xffef)
          (string #x20000) "-" (string #x2fa1f) "]")
  "Regexp matching one CJK character, for token estimation.
The count is measured with `how-many', which is C speed, so the estimate
does not walk the text character by character in Lisp.")

(defun yeah-context-estimate-tokens (text)
  "Estimate tokens in TEXT using Latin/CJK-aware character classes."
  (if (not (stringp text))
      0
    (let ((cjk (with-temp-buffer
                 (insert text)
                 (goto-char (point-min))
                 (how-many yeah-context--cjk-regexp))))
      (max 0 (ceiling (+ (/ (- (length text) cjk) 4.0)
                         (/ cjk 2.0)))))))

(defun yeah-context-tokens (text)
  "Return the estimated token count for TEXT."
  (yeah-context-estimate-tokens text))

(defun yeah-context-record-tokens (record)
  "Return the estimated token count for RECORD."
  (yeah-context-estimate-tokens (format "%S" record)))

(defconst yeah-context--fold-marker
  "[... %d characters of %d are not shown here; the whole result has %d lines ...]"
  "The marker the fold puts between the beginning and the end of a result.
The marker says how much of the result the model does not see: a fold that
hid the size of the result would be a cut with a better name.")

(defconst yeah-context-result-limit 600
  "How many characters of one result the model reads.
The transcript of a run and the summary of a compaction fold the result of a
tool with this limit, and the benchmark counts the share of the result that
reached the model with it.  One number, and every place that folds a result
folds it the same way.")

(defconst yeah-context-read-result-limit 4000
  "How many characters of the result of a reading tool the model reads.
A reading tool returns the content the model reasons about, and six hundred
characters of a file are a quarter of a screen: a model that was told a
quarter of a file asks for the file again, and the run pays for the same
bytes twice.  The limit is the width of the fold of a reading, and the fold
keeps the beginning and the end of it and says what it does not show.")

(defconst yeah-context-search-result-limit 1500
  "How many characters of the result of a searching tool the model reads.
The matches of a search are the answer of the search, and the head of the
list of them is not the whole of it: the limit is wider than the limit of
the result of a command and narrower than the limit of a reading.")

(defun yeah-context-result-limit-of (kind)
  "Return the limit of the fold of the result of a tool of KIND.
KIND is the kind of the call of the tool on the wire: \"read\", \"search\",
\"execute\", \"edit\" or \"other\".  The limit of a result follows the kind
of the call that made it: the conclusion of a command fits into six hundred
characters, and the content of a file does not."
  (cond ((equal kind "read") yeah-context-read-result-limit)
        ((equal kind "search") yeah-context-search-result-limit)
        (t yeah-context-result-limit)))

(defun yeah-context--fold-marker-of (omitted length lines)
  "Return the marker that says that OMITTED characters of LENGTH are not shown.
LINES is the number of lines the whole result has."
  (format yeah-context--fold-marker omitted length lines))

(defun yeah-context-fold (text &optional limit)
  "Return TEXT folded into LIMIT characters.
A text that fits into LIMIT is returned as it is.  A longer text is folded:
the beginning and the end of it are kept, the middle is left out, and the
fold says how much of it the model does not see.

The fold is computed from the whole of TEXT and not from a text that was cut
before: the end of the result of a tool holds the notice that the output was
truncated and the path of the artifact that holds the whole of it, and a fold
that was computed from a cut text would have thrown both away.  The model
that is told the size of the result and its end decides on a fuller picture
than the model that is given the beginning and nothing else."
  (unless (stringp text)
    (setq text (format "%S" text)))
  (let* ((limit (or limit yeah-context-result-limit))
         (length (length text)))
    (if (<= length limit)
        text
      (let* ((lines (1+ (cl-count ?\n text)))
             ;; The marker states how much is not shown, and its own size
             ;; decides how much room the beginning and the end have.  The
             ;; two are settled in two passes, and the second one knows the
             ;; size of the marker of the first.
             (room (max 0 (- limit (+ 2 (length (yeah-context--fold-marker-of
                                                (- length limit) length lines))))))
             (head (/ room 2))
             (tail (- room head))
             (omitted (- length (+ head tail)))
             (marker (yeah-context--fold-marker-of omitted length lines)))
        (concat (substring text 0 head)
                "\n" marker "\n"
                (substring text (- length tail) length))))))

(defun yeah-context--fold-args (args)
  "Return ARGS with every long string folded, or nil when nothing is folded.
The arguments of a call carry what the call writes: the content of a file is
an argument, and an argument that travels whole is a context that the model
reads and cannot use."
  (if (listp args)
      (let ((folded nil))
        (dolist (arg args)
          (push (if (and (stringp arg)
                          (> (length arg) yeah-context-result-limit))
                     (yeah-context-fold arg yeah-context-result-limit)
                   arg)
                folded))
        (setq folded (nreverse folded))
        (if (equal folded args) nil folded))
    nil))

(defun yeah-context-record-text (record)
  "Return the text of RECORD as the model reads it.
The payload of a record is folded with the limit of the context: the model
reads the beginning and the end of a result and not the whole of it.  The
arguments of a call are folded with the same limit, for the same reason.

The summary of a compaction is folded as well, and this is the reason: the
summary of the last compaction is the head of the projection of the session,
and the summarizer of the next compaction reads it.  A summary that is read
whole is carried into the summary that follows it, and the summary of a run
grows without bound: the live run of 2026-11-30 wrote four summaries in
thirty-five minutes, and each of them was longer than the one before it
(9 996, 12 639, 13 455 and 16 949 characters).  A fold of the summary keeps
the goal of the work and the plan of the work that is left, and leaves the
rest of it out, so that the summary stops growing.

This is the one place that says how big a record is on the road to the
model.  The measure of the context, the cut of a compaction and the prompt
of a summarizer read the record through this function, so that they speak
of the same text."
  (let* ((limit yeah-context-result-limit)
         (payload (plist-get record :payload))
         (summary (plist-get record :summary))
         (folded (and (stringp payload)
                      (> (length payload) limit)
                      (yeah-context-fold payload limit)))
         (folded-summary (and (stringp summary)
                              (> (length summary) limit)
                              (yeah-context-fold summary limit)))
         (folded-args (yeah-context--fold-args (plist-get record :args)))
         (text (copy-sequence record)))
    (when folded
      (setq text (plist-put text :payload folded)))
    (when folded-summary
      (setq text (plist-put text :summary folded-summary)))
    (when folded-args
      (setq text (plist-put text :args folded-args)))
    (format "%S" text)))

(defun yeah-context-record-tokens-as-read (record)
  "Return the estimated token count of RECORD as the model reads it."
  (yeah-context-estimate-tokens (yeah-context-record-text record)))

(defun yeah-context-calibrate (estimated info)
  "Calibrate ESTIMATED tokens against provider usage in INFO.
Return the new calibration, clamped to [0.5, 3.0].  Unknown or zero values
leave the previous calibration unchanged."
  (let* ((usage (and (listp info) (plist-get info :yeah-usage)))
         (actual (and usage (plist-get usage :input))))
    (if (and (numberp actual) (> actual 0)
             (numberp estimated) (> estimated 0))
        (setq yeah-context-token-calibration
              (max 0.5 (min 3.0 (/ (float actual) estimated))))
      yeah-context-token-calibration)))

(defun yeah-context-usage (records)
  "Return reported, estimated and total token usage for RECORDS.

The report of the provider and the estimate of the records are two values
and not one: the report is what the provider counted, and the estimate is
what the kernel counts of the records it holds.  The report of the run is
the sum of the reports of its requests, and the report of the last request
is the size of the window the provider saw: the two are told apart, because
the sum grows with the run and the window does not.  The tokens the
provider served from its cache are held apart as well, for the same
reason: they are part of the report of a request, and they say what the
window of the provider held again."
  (let ((reported 0)
        (latest 0)
        (folded 0)
        (raw 0)
        (cached 0)
        (cached-latest nil))
    (dolist (record records)
      (if (equal (plist-get record :type) "usage")
          (let ((tokens (+ (or (plist-get record :input) 0)
                           (or (plist-get record :output) 0)))
                (served (plist-get record :cached)))
            (setq reported (+ reported tokens)
                  latest tokens)
            (when (numberp served)
              (setq cached (+ cached served)
                    cached-latest served)))
        (setq folded (+ folded (yeah-context-record-tokens-as-read record))
              raw (+ raw (yeah-context-record-tokens record)))))
    (let ((calibrated (round (* folded yeah-context-token-calibration))))
      (list :reported reported :latest latest :estimated calibrated
            :folded-estimated folded
            :raw-estimated raw
            :calibration yeah-context-token-calibration
            :cached cached
            :cached-latest cached-latest
            :total (+ reported calibrated)))))

(defun yeah-context-size (records)
  "Return the estimated tokens of the context of a run that holds RECORDS.

The context is what the model reads: the model-facing projection, measured
with the fold of a result, and the tokens the provider reported for the last
request.  The report is the floor of the measure, because the window the
provider saw is at least that big.

The sum of the tokens the run has spent is not the context: it grows with
every request of the run, and a measure that grows with the run tells
nothing about the window of the model."
  (let ((usage (yeah-context-usage records)))
    (max (plist-get usage :estimated)
         (or (plist-get usage :latest) 0))))

(defun yeah-context-overflow-p (records &optional budget)
  "Return non-nil when RECORDS exceed BUDGET tokens.
The measure is the context of the run and not the sum of the tokens the run
has spent."
  (> (yeah-context-size records)
     (or budget yeah-context-default-budget
         yeah-context--default-budget)))

(defun yeah-context-prune (records &optional keep-chars)
  "Return a projected copy of RECORDS with old tool outputs marked pruned.
The input records are not modified.  KEEP-CHARS is the recent suffix retained
whole, defaulting to one quarter of the default token budget."
  (let* ((projected (mapcar (lambda (record) (copy-sequence record)) records))
         (texts (mapcar (lambda (record) (format "%S" record)) projected))
         (total (apply #'+ (mapcar #'length texts)))
         (keep (or keep-chars (/ yeah-context-default-budget 4)))
         (remaining total))
    (let ((index 0))
      (while (and (< index (length projected)) (> remaining keep))
        (let ((record (nth index projected)))
          (when (equal (plist-get record :type) "tool-end")
            (setq remaining (- remaining (length (nth index texts))))
            (setf (nth index projected)
                  (plist-put (plist-put record :pruned t)
                             :pruned-at
                             (format-time-string "%Y-%m-%dT%H:%M:%S%z")))))
        (setq index (1+ index))))
    projected))

(defun yeah-context-prune-session (session &optional keep-chars)
  "Record a pruning event for SESSION and return its projected records."
  (let ((keep (or keep-chars (/ yeah-context-default-budget 4))))
    (yeah-events-write session "pruning" :keep-chars keep)
    (yeah-context-prune (yeah-session-project session) keep)))

(defun yeah-context-project (session)
  "Return the current model-facing projection of SESSION."
  (let* ((records (yeah-session-records session))
         (latest nil))
    (dolist (record records)
      (when (equal (plist-get record :type) "pruning")
        (setq latest record)))
    (if latest
        (yeah-context-prune (yeah-session-project session)
                            (plist-get latest :keep-chars))
      (yeah-session-project session))))

(defun yeah-context-summarize-async (text transport callback &optional goal)
  "Ask TRANSPORT to summarize TEXT and deliver the result to CALLBACK.
CALLBACK receives (SUMMARY INFO).  SUMMARY is nil for provider failures,
non-string responses and blank answers.  The function returns immediately.

GOAL, when given, is the question the run is answering.  The summarizer
reads the work of the run and writes the goal of that work into its
summary; a summary of a session that holds several questions carries the
goal of the oldest of them, and the live run of 2026-12-01 answered the
question of the run before it because the summary was the only carrier of
a goal the model could see.  The goal names the question that the summary
must keep.

The provider answers in pieces, and the pieces are not the same thing: a
model that reasons sends its thinking before its answer, and the thinking is
the road to the answer, not the answer.  The request is over when the answer
arrives, and the result of the request is delivered once: a request that is
answered twice does not compact the context twice."
  (unless (functionp callback)
    (signal 'user-error (list "yeah-context-summarize-async: invalid callback")))
  (let ((transport (or transport
                       yeah-context--transport
                       (and (fboundp 'yeah-gptel-request)
                            #'yeah-gptel-request)))
        (delivered nil))
    (unless transport
      (signal 'user-error (list "yeah-context-summarize-async: no transport")))
    (funcall transport
             (concat
              (format yeah-context--summary-prompt text)
              (when (and (stringp goal) (not (string-blank-p goal)))
                (concat "\n\nThe question the run is answering is:\n\n"
                        goal
                        "\n\nKeep THIS question as the goal of the summary; do not replace it with a question of an older run.")))
             (lambda (response &optional info)
               (when (and (not delivered)
                          (yeah-answer-end-p response))
                 (setq delivered t)
                 (let ((summary (yeah-answer-text response)))
                   (funcall callback
                            (and (stringp summary)
                                 (not (string-blank-p summary))
                                 summary)
                            info)))))))

(defun yeah-context-summarize (text &optional transport)
  "Return a summary only when TRANSPORT answers synchronously.
This compatibility wrapper never waits.  For real asynchronous providers use
`yeah-context-summarize-async'.  A pending or failed answer signals
`user-error' instead of producing an empty authoritative summary."
  (let ((answered nil)
        (pending nil)
        (info nil))
    (yeah-context-summarize-async
     text transport
     (lambda (summary request-info)
       (setq answered summary info request-info pending t)))
    (cond
     (answered answered)
     (pending
      (signal 'user-error
              (list (format "yeah-context-summarize: no summary: %S" info))))
     (t
      (signal 'user-error
              (list "yeah-context-summarize: the provider did not answer; \
the answer is asynchronous, use the async API"))))))

(provide 'yeah-context)
;;; yeah-context.el ends here
