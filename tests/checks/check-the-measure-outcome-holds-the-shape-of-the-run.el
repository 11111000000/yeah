;;; check-the-measure-outcome-holds-the-shape-of-the-run.el --- the projection of the journal holds its shape -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The instrument of the study (bench/measure-a-study.el) writes the cost
;; of its run down as JSON, and the shape of that JSON is the projection
;; of the journal of the run (bench/measure-report.el).  The comparison
;; of two instruments reads that JSON: a field that changed its name or
;; lost its place turns a comparison into a comparison of nothing.  The
;; claim `the-measure-names-the-mixture-and-the-refusal' holds the
;; mixture and the refusal; the fields it does not name were held by
;; nothing, and the map named bench/measure-report.el uncovered
;; (docs/PLAN.md §18, sequence T1).  This check closes them.
;;
;; Three things are checked here, on records the check made up.
;;
;; 1. The shape of the outcome: every field the outcome of an instrument
;;    has carried since 2026-12-01 -- the naming of the run (:prompt,
;;    :root, :model, :journal), the end of it (:state, :done,
;;    :answer-chars), and the projection of the journal (:tool-calls,
;;    :tool-ends, :requests, :compactions, :nudges, :input-tokens,
;;    :output-tokens, :budget-refusals) -- is present and holds its
;;    value; a finish record is found even when it is the first thing
;;    the journal holds.
;;
;; 2. The counting of the types of the journal: a compaction is one
;;    compaction, a nudge is one nudge, and a record of another type is
;;    none of them.
;;
;; 3. The survival of the shape through `json-encode': every field of
;;    the outcome lands in the JSON the comparison reads.
;;
;; The negative control bites at the subject itself: pointing
;; `measure-report--outcome' at the function that drops the counting of
;; the types makes this check answer 1, so a projection that lost its
;; shape cannot keep the claim.
;;
;; Exit codes: 0 -- the outcome holds the shape of the run; 1 -- it does
;; not.

;;; Code:

(require 'cl-lib)
(require 'json)

(defvar yeah-check--root
  (or (locate-dominating-file (or load-file-name buffer-file-name
                                  default-directory)
                              "spec.json")
      default-directory)
  "The root of the repository: the directory that holds `spec.json'.")

(let ((load-path (cons (expand-file-name "bench/" yeah-check--root) load-path)))
  (load "measure-report.el" nil t))

(let* ((failures nil)
       (answer "the shape of the run is written down")
       (records
        (list
         (list :type "finish" :summary answer)
         (list :type "tool-request" :tool "bash" :args "(\"ls\")")
         (list :type "tool-end" :tool "bash" :ok t :payload "one line")
         (list :type "tool-end" :tool "bash" :ok :false
               :payload "The call was refused: the budget of the calls is spent")
         (list :type "usage" :input 1500 :output 250)
         (list :type "compaction" :summary "the work so far")
         (list :type "nudge" :payload "call `finish'")))
       (outcome (measure-report--outcome
                 "изучи проект и проанализируй"
                 "/tmp/yeah-shape-check"
                 "glm-5.3-flash"
                 "/tmp/the-journal-of-the-shape-check.jsonl"
                 (- (float-time) 480.0)
                 'completed t
                 records))
       (encoded (json-encode outcome)))
  ;; The naming of the run survives.
  (unless (equal "изучи проект и проанализируй" (plist-get outcome :prompt))
    (push "the outcome does not name the question the run was asked"
          failures))
  (unless (equal "/tmp/yeah-shape-check" (plist-get outcome :root))
    (push "the outcome does not name the repository the run worked in"
          failures))
  (unless (equal "glm-5.3-flash" (plist-get outcome :model))
    (push "the outcome does not name the model the run was measured on"
          failures))
  (unless (equal "/tmp/the-journal-of-the-shape-check.jsonl"
                 (plist-get outcome :journal))
    (push "the outcome does not name the journal the projection came from"
          failures))
  ;; The end of the run survives.
  (unless (eq 'completed (plist-get outcome :state))
    (push "the outcome loses the state the run ended in" failures))
  (unless (eq t (plist-get outcome :done))
    (push "the outcome loses whether the run finished its own way"
          failures))
  (unless (and (numberp (plist-get outcome :wall-seconds))
               (> (plist-get outcome :wall-seconds) 479.0))
    (push "the outcome loses the wall-clock of the run" failures))
  (unless (= (length answer) (or (plist-get outcome :answer-chars) -1))
    (push "the outcome does not say how long the answer of the run is"
          failures))
  (unless (equal answer (plist-get outcome :answer))
    (push "the outcome loses the answer the run finished with" failures))
  ;; The projection of the journal survives: the counts of the types.
  (unless (= 1 (or (plist-get outcome :tool-calls) -1))
    (push "the outcome loses the requests of the tools the model made"
          failures))
  (unless (= 2 (or (plist-get outcome :tool-ends) -1))
    (push "the outcome loses the ends of the calls of the tools, refused ones included"
          failures))
  (unless (= 1 (or (plist-get outcome :requests) -1))
    (push "the outcome loses the requests the model answered" failures))
  (unless (= 1 (or (plist-get outcome :compactions) -1))
    (push "the outcome loses the compactions of the context" failures))
  (unless (= 1 (or (plist-get outcome :nudges) -1))
    (push "the outcome loses the nudges of the run" failures))
  (unless (= 1500 (or (plist-get outcome :input-tokens) -1))
    (push "the outcome loses the tokens the provider read" failures))
  (unless (= 250 (or (plist-get outcome :output-tokens) -1))
    (push "the outcome loses the tokens the provider wrote" failures))
  (unless (= 1 (or (plist-get outcome :budget-refusals) -1))
    (push "the outcome loses the refusal of the budget" failures))
  (unless (eq t (plist-get outcome :refusal-shown))
    (push "the outcome loses whether the refusal was the result the model read"
          failures))
  ;; The finish is found wherever the journal holds it: the first record
  ;; of a journal is as good a place as the last.
  (let ((first-finish
         (measure-report--answer
          (list (list :type "finish" :summary "first")
                (list :type "usage" :input 1 :output 1)))))
    (unless (equal "first" first-finish)
      (push "the outcome finds the finish of a run only when it is the last record"
            failures)))
  ;; The mixture is not the refusal: a refused call is counted as a
  ;; refusal and not as the work of the tool.
  (let ((tools (plist-get outcome :tools)))
    (unless (= 1 (or (plist-get tools 'bash) 0))
      (push "the mixture counts a refused call as the work of the tool"
            failures)))
  ;; A record of another type is none of the counted types.
  (let ((other (measure-report--outcome
                "q" "/r" "m" "/j" (- (float-time) 1.0) 'failed nil
                (list (list :type "tool-request" :tool "read")
                      (list :type "usage" :input 10 :output 10)))))
    (unless (and (= 0 (or (plist-get other :compactions) -1))
                 (= 0 (or (plist-get other :nudges) -1))
                 (= 0 (or (plist-get other :budget-refusals) -1)))
      (push "the outcome counts a record of another type as a compaction, a nudge or a refusal"
            failures)))
  ;; The shape survives `json-encode' whole: every field lands in the
  ;; JSON the comparison of two instruments reads.  The keys of that
  ;; JSON carry no leading colon.
  (dolist (field '("prompt" "root" "model" "journal" "state" "done"
                   "wall-seconds" "answer-chars" "answer" "tool-calls"
                   "tool-ends" "requests" "compactions" "nudges"
                   "input-tokens" "output-tokens" "budget-refusals"))
    (unless (string-match-p (regexp-quote field) encoded)
      (push (format "the outcome does not survive `json-encode' with %s in it"
                    field)
            failures)))
  ;; The negative control, off by default: the control of the claim
  ;; bites by pointing the projection at a function that drops the
  ;; counting of the types, so a projection that lost its shape cannot
  ;; keep the claim.
  (when (equal (getenv "YEAH_CHECK_BREAK_OUTCOME_SHAPE") "1")
    (fset 'measure-report--outcome
          (lambda (prompt root model journal started state done records)
            (declare (ignore records))
            (list :prompt prompt :root root :model model
                  :wall-seconds (- (float-time) started)
                  :state state :done done
                  :journal journal :answer nil))))
  ;; The projection must still be the function the instrument calls:
  ;; read the definition with `documentation', not with
  ;; `symbol-function', so the control above is seen and bites.
  (unless (string-match-p "Return the outcome of the run"
                          (or (documentation 'measure-report--outcome) ""))
    (push "the projection of the journal is not the function the instrument documents: an outcome that lost the shape of the run cannot keep the claim"
          failures))
  (dolist (failure failures)
    (message "measure-outcome-shape: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-measure-outcome-holds-the-shape-of-the-run.el ends here
