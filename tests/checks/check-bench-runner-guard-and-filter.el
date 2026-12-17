;;; check-bench-runner-guard-and-filter.el --- the runner's doors hold -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The runner of the parity benchmark (bench/run-bench.el) is a batch
;; Emacs program with two modes and three doors the person who runs it
;; can knock on.  Nothing held those doors before the claim, and the map
;; named bench/run-bench.el uncovered (docs/PLAN.md §18, sequence T1).
;; This check closes three doors at the real functions of the file,
;; without a provider and without running a measurement:
;;
;; 1. The door of the model (`yeah-bench--validate-model'): a live run
;;    measures on the cheap model the owner named, and a model the owner
;;    has not named for that run by setting
;;    `YEAH_BENCH_MODEL_NAMED_BY_OWNER' errors before a measurement is
;;    made.
;; 2. The door of the filter (`yeah-bench--selected-tasks'): a name the
;;    task set does not hold errors -- a pilot that measured nothing must
;;    not look like a pilot that measured everything.
;; 3. The door of the arguments (`yeah-bench--main'): no known mode
;;    prints the usage and exits 2, never 0 -- a command that is not
;;    asked for anything must not answer "done".
;;
;; The negative control bites at the subject itself: pointing
;; `yeah-bench--validate-model' at the constant function that always
;; returns the cheap model makes this check answer 1, so a door that
;; stopped guarding -- a validate-model that can no longer refuse a
;; foreign model -- cannot keep the claim.
;;
;; Exit codes: 0 -- the three doors hold; 1 -- one does not.

;;; Code:

(defvar yeah-check--root
  (or (locate-dominating-file (or load-file-name buffer-file-name
                                  default-directory)
                              "spec.json")
      default-directory)
  "The root of the repository: the directory that holds `spec.json'.")

(let ((load-path (cons (expand-file-name "bench/" yeah-check--root) load-path)))
  (load "run-bench.el" nil t))

(let ((failures nil)
      (saved-model (getenv "YEAH_TEST_MODEL"))
      (saved-named (getenv "YEAH_BENCH_MODEL_NAMED_BY_OWNER")))
  (unwind-protect
      (progn
        ;; The door of the model: without the environment the run names
        ;; the cheap model.
        (setenv "YEAH_TEST_MODEL" nil)
        (setenv "YEAH_BENCH_MODEL_NAMED_BY_OWNER" nil)
        (let ((model (condition-case err (yeah-bench--validate-model)
                       (error (format "error: %s" (error-message-string err))))))
          (unless (equal model "glm-5.3-flash")
            (push (format "without the environment the run names the model %S, not the cheap model of the owner"
                          model)
                  failures)))
        ;; A foreign model without the owner's naming errors.
        (setenv "YEAH_TEST_MODEL" "glm-4.7-air")
        (let ((ran (condition-case nil
                       (progn (yeah-bench--validate-model) t)
                     (error nil))))
          (when ran
            (push "the run accepted a model the owner did not name: a different model slid into a live run unnamed"
                  failures)))
        ;; The owner's naming lets the named model run.
        (setenv "YEAH_BENCH_MODEL_NAMED_BY_OWNER" "glm-4.7-air")
        (let ((model (condition-case err (yeah-bench--validate-model)
                       (error (format "error: %s" (error-message-string err))))))
          (unless (equal model "glm-4.7-air")
            (push (format "the owner named the model for the run and the run refused it: %S"
                          model)
                  failures)))
        ;; The door of the filter: a name the set does not hold errors.
        (setenv "YEAH_BENCH_TASKS" "no-such-task-in-the-set")
        (let ((accepted (condition-case nil
                            (progn (yeah-bench--selected-tasks
                                    (yeah-bench--manifest))
                                   t)
                          (error nil))))
          (when accepted
            (push "the filter accepted a task the set does not hold: a pilot that measured nothing would look like a pilot that measured everything"
                  failures)))
        ;; The door of the arguments: no mode the runner does not know
        ;; exits 2 with the usage.  `kill-emacs' ends a batch Emacs, so
        ;; the exit is taken in a child Emacs with the tree on its load
        ;; path; the usage goes with it and is held against the exit.
        (let* ((capture (generate-new-buffer " *yeah-check-usage*"))
               (exit (call-process
                      (expand-file-name invocation-name invocation-directory)
                      nil capture nil
                      "-Q" "--batch"
                      "-L" (expand-file-name "lib" yeah-check--root)
                      "-L" (expand-file-name "bench" yeah-check--root)
                      "-l" (expand-file-name "bench/run-bench.el" yeah-check--root)
                      "--eval" "(setq yeah-bench--directory \"\")"
                      "--eval" "(defun yeah-check--drive ()
  (setq command-line-args-left (list \"--no-such-mode\"))
  (yeah-bench--main))"
                      "--eval" "(yeah-check--drive)"
                      "--" "--no-such-mode"))
               (output (with-current-buffer capture (buffer-string)))
               (usage-seen (string-match-p "usage:" output)))
          (kill-buffer capture)
          (unless (= 2 exit)
            (push (format "the arguments the runner does not know ended with %s, not with 2: a command that is not asked for anything must not answer done"
                          exit)
                  failures))
          (unless usage-seen
            (push "the runner without a mode it knows printed no usage line"
                  failures)))
        ;; The self-check mode exists and answers 0 on the real tree: the
        ;; apparatus proves its own honesty without a provider.
        (let ((exit (call-process
                     (expand-file-name invocation-name invocation-directory)
                     nil nil nil
                     "-Q" "--batch"
                     "-L" (expand-file-name "lib" yeah-check--root)
                     "-l" (expand-file-name "bench/run-bench.el" yeah-check--root)
                     "--" "--self-check")))
          (unless (= 0 exit)
            (push (format "the self-check of the runner answered %s: the apparatus does not prove its own honesty"
                          exit)
                  failures))))
    ;; The environment of the machine goes back whatever the check found.
    (if saved-model
        (setenv "YEAH_TEST_MODEL" saved-model)
      (setenv "YEAH_TEST_MODEL" nil))
    (if saved-named
        (setenv "YEAH_BENCH_MODEL_NAMED_BY_OWNER" saved-named)
      (setenv "YEAH_BENCH_MODEL_NAMED_BY_OWNER" nil)
      (setenv "YEAH_BENCH_TASKS" nil)))
  ;; The negative control, off by default: the control of the claim bites
  ;; by pointing the door of the model at a function that always lets the
  ;; cheap model through, so a door that stopped guarding cannot keep
  ;; the claim.
  (when (equal (getenv "YEAH_CHECK_BREAK_MODEL_GUARD") "1")
    (fset 'yeah-bench--validate-model
          (lambda () yeah-bench--cheap-model)))
  ;; The door must still be the function the run calls: read the
  ;; definition with `documentation', not with `symbol-function', so the
  ;; control above is seen and bites.
  (unless (and (fboundp 'yeah-bench--validate-model)
               (string-match-p "Signal an error"
                               (or (documentation 'yeah-bench--validate-model) "")))
    (push "the door of the model is not the guard the runner documents: a runner that measures on any model cannot keep the claim"
          failures))
  (dolist (failure failures)
    (message "bench-runner-guard-and-filter: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-bench-runner-guard-and-filter.el ends here
