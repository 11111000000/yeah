;;; check-the-measure-names-the-mixture-and-the-refusal.el --- the instrument names what the run did -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The instrument of the study (bench/measure-a-study.el) runs a question
;; against a real provider, so the instrument itself cannot be run inside a
;; check.  The outcome it writes is a projection of the journal of the run,
;; and the projection lives in bench/measure-report.el, where this check
;; holds it against records the check made up.
;;
;; Three things are checked here.
;;
;; 1. The mixture of the tools: the outcome counts every tool that ran
;;    with its count, and a call the run refused is not counted as the
;;    work of the tool.
;; 2. The refusal of the budget: the outcome says how many calls the run
;;    refused and whether one of those refusals was the result the model
;;    read -- the thing the live run of 2026-12-01 did not have, when the
;;    run swallowed the calls of the model and no report was written.
;; 3. The outcome survives `json-encode' as the object the comparison of
;;    two instruments reads.
;;
;; Exit codes: 0 -- the instrument names what the run did; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'json)

(defvar yeah-check--root
  (or (locate-dominating-file (or load-file-name buffer-file-name
                                  default-directory)
                              "spec.json")
      default-directory)
  "The root of the repository: the directory that holds `spec.json'.")

(load (expand-file-name "bench/measure-report.el" yeah-check--root))

(let* ((summary "the study of the project is written down")
       (records
        (list
         (list :type "tool-end" :tool "bash" :ok t
               :payload "the output of the build")
         (list :type "tool-end" :tool "bash" :ok t
               :payload "the output of the tests")
         (list :type "tool-end" :tool "read" :ok t
               :payload "the file the run read")
         (list :type "tool-end" :tool "project-digest" :ok t
               :payload "the digest of the project")
         (list :type "tool-end" :tool "finish" :ok t
               :payload summary)
         ;; the call the run refused: the budget of the calls was spent,
         ;; and the refusal is the result the model read
         (list :type "tool-end" :tool "bash" :ok :false
               :payload (concat "The call was refused: The budget of the "
                                "calls of this run is spent: 5 calls.  Do not "
                                "call more tools.  Call `finish' now with a "
                                "summary of what you have established."))
         (list :type "tool-request" :tool "bash" :args "(\"make\")")
         (list :type "usage" :input 2000 :output 100)
         (list :type "compaction" :summary "the work so far")
         (list :type "nudge" :payload "call `finish'")
         (list :type "finish" :summary summary)))
       (outcome
        (measure-report--outcome "изучи проект и проанализируй"
                                 "/tmp/yeah-study-check"
                                 "MiniMax-M3.1-Flash"
                                 "/tmp/the-journal-of-the-check.jsonl"
                                 (- (float-time) 640.0)
                                 'completed t
                                 records))
       (tools (plist-get outcome :tools))
       (encoded (json-encode outcome))
       (failures nil))
  (unless (= 2 (or (plist-get tools 'bash) 0))
    (push (format "the mixture counts %s bash calls, not the two that ran: a call the run refused is not the work of the tool"
                  (prin1-to-string (plist-get tools 'bash)))
          failures))
  (unless (= 1 (or (plist-get tools 'read) 0))
    (push "the mixture does not count the call of `read'"
          failures))
  (unless (= 1 (or (plist-get tools 'project-digest) 0))
    (push "the mixture does not count the call of `project-digest'"
          failures))
  (unless (= 1 (or (plist-get tools 'finish) 0))
    (push "the mixture does not count the call of `finish'"
          failures))
  (unless (= 1 (or (plist-get outcome :budget-refusals) -1))
    (push (format "the outcome says the run refused %s calls, not the one the journal holds"
                  (prin1-to-string (plist-get outcome :budget-refusals)))
          failures))
  (unless (eq t (plist-get outcome :refusal-shown))
    (push (format "the outcome does not say that the refusal was the result the model read: %S"
                  (plist-get outcome :refusal-shown))
          failures))
  (let ((other (measure-report--refusals
                (list (list :type "tool-end" :tool "bash" :ok :false
                            :payload "Error: the shell of the agent refuses this command: find -delete removes in place")))))
    (unless (and (= 1 (nth 0 other)) (null (nth 1 other)))
      (push "a refusal of another kind is counted as the refusal the model read"
            failures)))
  (unless (= (length summary) (or (plist-get outcome :answer-chars) -1))
    (push "the outcome does not say how long the answer of the run is"
          failures))
  (unless (eq 'completed (plist-get outcome :state))
    (push "the outcome loses the state the run ended in"
          failures))
  (unless (= 1 (or (plist-get outcome :tool-calls) -1))
    (push "the outcome loses the requests of the tools the model made"
          failures))
  (unless (= 2000 (or (plist-get outcome :input-tokens) -1))
    (push "the outcome loses the tokens the provider reported"
          failures))
  (unless (string-match-p "budget-refusals" encoded)
    (push "the outcome does not survive `json-encode' with the refusal of the budget in it"
          failures))
  (unless (string-match-p "project-digest" encoded)
    (push "the outcome does not survive `json-encode' with the mixture of the tools in it"
          failures))
  (dolist (failure failures)
    (message "measure: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-measure-names-the-mixture-and-the-refusal.el ends here
