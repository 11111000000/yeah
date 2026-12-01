;;; measure-a-study.el --- measure one study task against a real provider -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The measurement of one question against a real provider: the same
;; question, the same repository, the same model, and the count of what the
;; run cost.  It is the instrument of the comparison of the code of one
;; checkout with the code of another: the question is given as the argument
;; of the command, the repository as the second one, and the cost is written
;; down as JSON.
;;
;; The tool surface of the run is the whole registry and the profile is
;; `auto', so that the run is the run of a person who asked a question of
;; the agent of a repository and nobody answered the permissions.
;;
;; Usage:
;;
;;   emacs -Q --batch -L lib -l bench/measure-a-study.el -- \
;;     "the question" "/path/to/the/repository" "/path/to/the/result.json"
;;
;; The provider is named by the environment: YEAH_MEASURE_KEY, or
;; YEAH_ACP_KEY, or YEAH_TEST_KEY; YEAH_MEASURE_HOST, YEAH_MEASURE_MODEL
;; and YEAH_MEASURE_ENDPOINT name the rest of it.

;;; Code:

(require 'cl-lib)
(require 'json)

(defun measure--env (&rest names)
  "Return the value of the first of NAMES that the environment holds."
  (let ((value nil))
    (dolist (name names)
      (unless value
        (let ((candidate (getenv name)))
          (when (and (stringp candidate) (not (string-blank-p candidate)))
            (setq value candidate)))))
    value))

(defun measure--number (records type)
  "Return how many records of TYPE the RECORDS hold."
  (length (cl-remove-if-not (lambda (record)
                              (equal type (plist-get record :type)))
                            records)))

(defun measure--sum (records type field)
  "Return the sum of FIELD over the records of TYPE in RECORDS."
  (let ((sum 0))
    (dolist (record records)
      (when (equal type (plist-get record :type))
        (let ((value (plist-get record field)))
          (when (numberp value)
            (setq sum (+ sum value))))))
    sum))

(defun measure--system-prompt (root)
  "Return the system prompt of the run against the repository ROOT.
The prompt is the prompt of the product: the harness under test builds it,
so the measurement measures the product and not an instrument of it.  The
harness that has no prompt of its own gets the prelude of the harness and
the directory, which is what the product asked before the prompt had a map
of the project in it."
  (if (fboundp 'yeah-product--system-prompt)
      (yeah-product--system-prompt root)
    (concat yeah-gptel-prelude
            (format "\nYou are working in the directory %s.\n" root))))

(defun measure--run (prompt root)
  "Run PROMPT against the repository ROOT and return the outcome."
  (require 'gptel)
  (require 'gptel-openai)
  (require 'gptel-openai-responses)
  (require 'yeah-control)
  (require 'yeah-gptel)
  (require 'yeah-perm)
  (require 'yeah-product)
  (require 'yeah-session)
  (require 'yeah-turn)
  (let* ((key (measure--env "YEAH_MEASURE_KEY" "YEAH_ACP_KEY" "YEAH_TEST_KEY"))
         (host (or (measure--env "YEAH_MEASURE_HOST" "YEAH_ACP_HOST") "api.minimaxi.chat"))
         (model (or (measure--env "YEAH_MEASURE_MODEL" "YEAH_ACP_MODEL") "MiniMax-M3.1-Flash"))
         (endpoint (or (measure--env "YEAH_MEASURE_ENDPOINT" "YEAH_ACP_ENDPOINT") "/v1/responses"))
         (session-root (make-temp-file "yeah-measure" t))
         (session (yeah-session-open "measure" session-root))
         (backend nil)
         (control nil)
         (turn nil)
         (started (float-time)))
    (unless key
      (error "measure-a-study: no provider key in the environment"))
    (setq backend
          (if (string-match-p "responses" endpoint)
              (gptel-make-openai-responses "yeah-measure"
                                           :host host
                                           :endpoint endpoint
                                           :key key
                                           :models (list (intern model)))
            (gptel-make-openai "yeah-measure"
                               :host host
                               :endpoint endpoint
                               :key key
                               :models (list (intern model)))))
    ;; Nobody answers the permissions: the profile of the run is `auto'.
    (yeah-perm-rules-reset-for-test)
    (yeah-perm-rules-add (yeah-perm-rule-make "*" "*" 'allow))
    (setq control
          (yeah-control-new
           session
           (lambda (request callback)
             (yeah-gptel-request request callback
                                 :backend backend
                                 :model (intern model)
                                 :system (measure--system-prompt root)
                                 :tools (mapcar #'yeah-gptel-tool-for (yeah-tools-names))))
           #'yeah-approval-policy-decision
           nil 3))
    ;; The deadline of the run is the deadline of the service: a run of the
    ;; product is bounded in time, and the measurement of the product must
    ;; be bounded in time too.
    (yeah-control-submit control prompt (list :deadline-seconds 1800) nil)
    (setq turn (yeah-control-active-turn control))
    (unless turn
      (error "measure-a-study: the run did not start"))
    (let ((deadline (+ (float-time) 3600)))
      (while (and (not (yeah-turn-done turn))
                  (< (float-time) deadline))
        (accept-process-output nil 0.05)))
    (let ((records (yeah-session-records session)))
      (list :prompt prompt
            :root root
            :model model
            :wall-seconds (- (float-time) started)
            :state (yeah-turn-state turn)
            :done (yeah-turn-done turn)
            :tool-calls (measure--number records "tool-request")
            :tool-ends (measure--number records "tool-end")
            :requests (measure--number records "usage")
            :compactions (measure--number records "compaction")
            :nudges (measure--number records "nudge")
            :input-tokens (measure--sum records "usage" :input)
            :output-tokens (measure--sum records "usage" :output)
            :journal (plist-get session :path)
            :answer (let ((record (cl-find-if
                                   (lambda (candidate)
                                     (equal "finish" (plist-get candidate :type)))
                                   records)))
                       (when record
                         (plist-get record :summary)))))))

(let* ((args (let ((rest (append command-line-args-left nil)))
                (while (and rest (not (equal (car rest) "--")))
                  (setq rest (cdr rest)))
                (if (and rest (equal (car rest) "--")) (cdr rest) rest)))
       (prompt (nth 0 args))
       (root (nth 1 args))
       (out (nth 2 args)))
  (unless (and prompt root)
    (error "measure-a-study: the question and the repository are needed"))
  (let ((outcome (measure--run prompt root)))
    (with-temp-file (or out "/tmp/measure-a-study.json")
      (insert (json-encode outcome)))
    (message "measure: %s calls, %s requests, %.1f minutes, %s in / %s out"
             (plist-get outcome :tool-calls)
             (plist-get outcome :requests)
             (/ (plist-get outcome :wall-seconds) 60.0)
             (plist-get outcome :input-tokens)
             (plist-get outcome :output-tokens))
    (kill-emacs 0)))
