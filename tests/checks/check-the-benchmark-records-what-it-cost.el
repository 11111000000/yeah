;;; check-the-benchmark-records-what-it-cost.el --- the ledger of the benchmark says what a run cost -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The benchmark of the project answered one question -- did the task pass --
;; and the answer was a verdict without a price.  The journal of a run already
;; holds the price: every request of the run wrote a record of the usage with
;; the tokens of the request, and every call of a tool wrote a record of the
;; end of the call.  The runner of the benchmark read none of it, so a run that
;; solved the task in three calls and a run that solved it in a hundred looked
;; the same in the ledger of the measurements.
;;
;; The comparison with another harness therefore could not be a comparison of
;; what the tasks cost: it was a comparison of the counts of the tasks.
;;
;; Three things are checked here.
;;
;; 1. The reader of the cost says what the journal of a run holds: the input
;;    tokens, the output tokens, the number of the calls of the tools and the
;;    number of the requests to the model.
;; 2. The record of a measurement carries the cost, and the file of the results
;;    writes it -- the tokens, the calls, the requests and the wall-clock of
;;    the run.
;; 3. A journal that is not there, and a journal that a run left half written,
;;    are read without dying and without a price.
;;
;; The control of the claim is the reader that counts nothing: when it is
;; replaced by a reader that answers zeros, the check must fail.
;;
;; No network is touched and no model is called.
;;
;; Exit codes: 0 -- the benchmark records what a run cost; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'json)

(defun yeah-check--root ()
  "Return the root of the project."
  (expand-file-name default-directory))

(load (expand-file-name "bench/run-bench.el" (yeah-check--root)) nil t)

(defun yeah-check--write-journal (path records)
  "Write RECORDS into the journal at PATH, one record per line."
  (with-temp-file path
    (dolist (record records)
      (insert (json-encode record))
      (insert "\n"))))

(defun yeah-check--file-holds (file needle)
  "Return non-nil when FILE holds NEEDLE."
  (with-temp-buffer
    (insert-file-contents file)
    (goto-char (point-min))
    (and (re-search-forward (regexp-quote needle) nil t) t)))

(defun yeah-check--usage (input output)
  "Return a record of the usage of a request."
  (list (cons 'type "usage")
        (cons 'input input)
        (cons 'output output)))

(defun yeah-check--tool-end (name)
  "Return a record of the end of the call of the tool NAME."
  (list (cons 'type "tool-end") (cons 'tool name)))

(let* ((failures nil)
       (root (make-temp-file "yeah-bench-cost" t))
       (journal (expand-file-name "run.jsonl" root))
       (result nil))

  (unwind-protect
      (progn
        ;; 1. the reader says what the journal holds.
        (yeah-check--write-journal
         journal
         (list (yeah-check--usage 100 20)
               (yeah-check--usage 50 5)
               (yeah-check--tool-end "read")
               (yeah-check--tool-end "edit")
               (list (cons 'type "assistant-message"))))
        (let ((cost (yeah-bench--journal-cost journal)))
          (unless (equal (alist-get :input-tokens cost) 150)
            (push (format "the reader says %S input tokens and the journal holds 150"
                          (alist-get :input-tokens cost))
                  failures))
          (unless (equal (alist-get :output-tokens cost) 25)
            (push (format "the reader says %S output tokens and the journal holds 25"
                          (alist-get :output-tokens cost))
                  failures))
          (unless (equal (alist-get :tool-calls cost) 2)
            (push (format "the reader says %S calls of tools and the journal holds 2"
                          (alist-get :tool-calls cost))
                  failures))
          (unless (equal (alist-get :model-requests cost) 2)
            (push (format "the reader says %S requests to the model and the journal holds 2"
                          (alist-get :model-requests cost))
                  failures)))

        ;; 2. the record of a measurement carries the cost.
        (let* ((measurement (list :task "a-task"
                                   :harness "yeah"
                                   :status "passed"
                                   :check-exit 0
                                   :reason "the check exited 0"
                                   :cost (cons (cons :wall-clock-seconds 1.5)
                                               (yeah-bench--journal-cost journal))))
               (file (expand-file-name "result.jsonl" root)))
          (yeah-bench--write-result file measurement)
          (setq result file)
          (let* ((text (with-temp-buffer (insert-file-contents file)
                         (buffer-string)))
                 (record (json-parse-string text :object-type 'alist)))
            (unless (equal (alist-get 'input_tokens record) 150)
              (push (format "the record of the measurement says %S input tokens and the journal holds 150"
                            (alist-get 'input_tokens record))
                    failures))
            (unless (equal (alist-get 'tool_calls record) 2)
              (push (format "the record of the measurement says %S calls of tools and the journal holds 2"
                            (alist-get 'tool_calls record))
                    failures))
            (unless (equal (alist-get 'wall_clock_seconds record) 1.5)
              (push (format "the record of the measurement says %S seconds and the run took 1.5"
                            (alist-get 'wall_clock_seconds record))
                    failures))
            ;; the old shape of a result still reads: the old fields are there.
            (unless (equal (alist-get 'status record) "passed")
              (push "the record of the measurement lost the status it always had"
                    failures))))

        ;; 2c. the wall-clock is measured by the runner and not read from the
        ;;     journal: a journal holds no record of the time.
        (unless (yeah-check--file-holds (expand-file-name "bench/run-bench.el"
                                                           (yeah-check--root))
                                         ":wall-clock-seconds")
          (push "the runner does not measure the wall-clock of the run" failures))
        (unless (yeah-check--file-holds (expand-file-name "bench/run-bench.el"
                                                           (yeah-check--root))
                                         "float-time")
          (push "the runner does not hold the clock of the run" failures))

        ;; 3. a journal that is not there and a journal that is half written.
        (let ((cost (yeah-bench--journal-cost (expand-file-name "no-such.jsonl" root))))
          (unless (and (equal (alist-get :input-tokens cost) 0)
                       (equal (alist-get :tool-calls cost) 0))
            (push "a journal that is not there is read with a price" failures)))
        (yeah-check--write-journal journal (list (yeah-check--usage 7 3)))
        (with-temp-file journal (insert "{\"type\":\"usage\",\"input\":7"))
        (let ((cost (yeah-bench--journal-cost journal)))
          (unless (and (integerp (alist-get :input-tokens cost))
                       (integerp (alist-get :tool-calls cost)))
            (push "a journal that a run left half written is not read" failures))))
    (dolist (file (list journal result))
      (ignore-errors (delete-file file)))
    (ignore-errors (delete-directory root t)))

  (dolist (failure failures)
    (message "bench-cost: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-benchmark-records-what-it-cost.el ends here
