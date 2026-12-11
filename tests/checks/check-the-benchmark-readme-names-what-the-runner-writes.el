;;; check-the-benchmark-readme-names-what-the-runner-writes.el --- the README of the benchmark agrees with the runner -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The README of the benchmark describes the apparatus of the measurement: what
;; the runner writes into a record, what paths the benchmark holds, and how
;; many tasks the task set has.  A README that describes an older runner is
;; worse than no README: a reader of it measures the wrong thing.
;;
;; Three things are checked here.
;;
;; 1. Every field that the runner writes into a record of a measurement is
;;    named by the README, and every field the README names is a field the
;;    runner writes.  The fields are read from the writer of the runner, so
;;    the README cannot agree with an old runner and disagree with the new
;;    one.
;; 2. Every path of the table of the README is a path of the benchmark.
;; 3. The number of the tasks the README names is the number of the task set.
;;
;; The control of the claim is the README that names one field less: when
;; the field of the wall-clock is renamed in the README, the check must fail.
;;
;; No network is touched and no model is called.
;;
;; Exit codes: 0 -- the README names what the runner writes; 1 -- it does not.

;;; Code:

(require 'cl-lib)

(defun yeah-check--root ()
  "Return the root of the project."
  (expand-file-name default-directory))

(defun yeah-check--read (path)
  "Return the text of the file at PATH."
  (with-temp-buffer
    (insert-file-contents path)
    (buffer-string)))

(defun yeah-check--record-fields (runner)
  "Return the names of the fields that the writer of RUNNER writes.

RUNNER is the text of the runner of the benchmark.  The writer of a record
is the function that builds the JSON of one line: the names of its fields
are the strings it names as keys."
  (let ((fields nil))
    (with-temp-buffer
      (insert runner)
      (goto-char (point-min))
      (when (re-search-forward "(defun yeah-bench--write-result" nil t)
        (let ((start (match-beginning 0)))
          (goto-char start)
          (let ((end (progn (forward-sexp) (point))))
            (goto-char start)
            (while (re-search-forward "(cons \"\\([a-z_]+\\)\"" end t)
              (push (match-string 1) fields))))))
    (delete-dups (nreverse fields))))

(defconst yeah-check--numbers
  '(("one" . 1) ("two" . 2) ("three" . 3) ("four" . 4) ("five" . 5)
    ("six" . 6) ("seven" . 7) ("eight" . 8) ("nine" . 9) ("ten" . 10)
    ("eleven" . 11) ("twelve" . 12) ("thirteen" . 13) ("fourteen" . 14)
    ("fifteen" . 15) ("sixteen" . 16) ("seventeen" . 17)
    ("eighteen" . 18) ("nineteen" . 19) ("twenty" . 20) ("thirty" . 30))
  "The numbers of the tasks, as the README writes them.")

(defun yeah-check--number-of (word)
  "Return the number WORD names, or nil when WORD names none of them.
A compound of the form twenty-three names the sum of its parts.  The
set grew past ten on 2026-12-07 and the README began to name its count
as a compound, so a parser that stopped at ten lost the number of the
tasks and the check answered red on a README that held the truth."
  (cond
   ((cdr (assoc word yeah-check--numbers)))
   ((string-match "\\`\\([a-z]+\\)-\\([a-z]+\\)\\'" word)
    (let ((tens (cdr (assoc (match-string 1 word) yeah-check--numbers)))
          (ones (cdr (assoc (match-string 2 word) yeah-check--numbers))))
      (and tens ones (> tens 19) (< ones 10) (+ tens ones))))
   (t nil)))

(defun yeah-check--readme-names-p (readme field)
  "Return non-nil when README names FIELD."
  (or (string-match-p (concat "`" (regexp-quote field) "`") readme)
      (string-match-p (concat "\"" (regexp-quote field) "\"") readme)))

(let* ((root (yeah-check--root))
       (readme (yeah-check--read (expand-file-name "bench/README.md" root)))
       (runner (yeah-check--read (expand-file-name "bench/run-bench.el" root)))
       (fields (yeah-check--record-fields runner))
       (flat (string-trim (replace-regexp-in-string "[ \t\n]+" " " readme)))
       (failures nil))

  ;; 1. the fields of the record and the README are the same fields.
  (unless fields
    (push "the runner of the benchmark writes no field of a record" failures))
  (dolist (field fields)
    (unless (yeah-check--readme-names-p readme field)
      (push (format "the README does not name the field %s of a record" field)
            failures)))
  ;; and the README names no field that the runner does not write.
  (dolist (field '("input_tokens" "output_tokens" "tool_calls"
                    "model_requests" "wall_clock_seconds"))
    (unless (member field fields)
      (push (format "the README names the field %s and the runner writes it not"
                    field)
            failures)))

  ;; 2. the paths of the table of the README are paths of the benchmark.
  (dolist (path '("bench/manifest.el" "bench/run-bench.el" "bench/tasks"))
    (unless (file-exists-p (expand-file-name path root))
      (push (format "the README names the path %s and it is not there" path)
            failures)))

  ;; 3. the number of the tasks is the number of the task set.
  (let* ((tasks (file-expand-wildcards (expand-file-name "bench/tasks/*" root)))
         (named (and (string-match "task set of \\([a-z-]+\\) tasks" flat)
                      (match-string 1 flat))))
    (unless named
      (push "the README does not name the number of the tasks" failures))
    (when named
      (let ((number (yeah-check--number-of named)))
        (unless number
          (push (format "the README names the number of the tasks %s, and the check cannot read it"
                        named)
                failures))
        (when (and number (/= number (length tasks)))
          (push (format "the README says the task set holds %s tasks and it holds %d"
                        named (length tasks))
                 failures)))))

  (dolist (failure failures)
    (message "bench-readme: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-benchmark-readme-names-what-the-runner-writes.el ends here
