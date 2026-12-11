;;; check-the-bench-runs-on-the-cheap-model.el --- the benchmark runs on the cheap model -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can use it under the terms of the
;; Apache License, Version 2.0.

;;; Commentary:
;;
;; The owner decided on 2026-12-08 that every live model run of a test
;; goes on the cheap GLM model, glm-5.3-flash, and that a large model
;; is not a test target unless the owner names it for that run.  The
;; benchmark is a live model run: the runner of the benchmark used to
;; read YEAH_TEST_MODEL and hand whatever it found to the provider, so
;; the rule lived in the documents and the door stood open.
;;
;; The runner now validates the model before it measures: the default
;; is the cheap model, and a different model runs only when the owner
;; names it for that run by setting YEAH_BENCH_MODEL_NAMED_BY_OWNER.
;;
;; Four things are checked here.
;;
;; 1. With no model named the validation answers the cheap model.
;; 2. A model that is not the cheap one, with no owner naming it, is
;;    refused with an error that names both models and the door.
;; 3. A model the owner named for the run passes the validation.
;; 4. The runner itself refuses a measurement on a model the owner did
;;    not name, before any task runs and before any provider is asked.
;;
;; The control of the claim is the refusal taken out: when the
;; condition of the validation is replaced by nil, the second and the
;; fourth legs must fail by their own assertions.
;;
;; Exit codes: 0 -- the benchmark runs on the cheap model; 1 -- it
;; does not.

;;; Code:

(require 'cl-lib)

(defun yeah-check--root ()
  "Return the root of the project."
  (expand-file-name default-directory))

(load (expand-file-name "bench/run-bench.el" (yeah-check--root)) nil t)

(defun yeah-check--with-env (bindings thunk)
  "Run THUNK with the environment of BINDINGS, then put the old one back."
  (let ((old (mapcar (lambda (name) (cons name (getenv name)))
                     (mapcar #'car bindings)))
        (failures nil))
    (dolist (binding bindings)
      (setenv (car binding) (cdr binding)))
    (unwind-protect
        (funcall thunk)
      (dolist (saved old)
        (if (cdr saved)
            (setenv (car saved) (cdr saved))
          (setenv (car saved) nil))))))

(let ((failures nil))
  ;; 1. no model named: the cheap model.
  (yeah-check--with-env
   '(("YEAH_TEST_MODEL" . nil)
     ("YEAH_BENCH_MODEL_NAMED_BY_OWNER" . nil))
   (lambda ()
     (let ((model nil)
           (refused nil))
       (condition-case err
           (setq model (yeah-bench--validate-model))
         (error (setq refused (error-message-string err))))
       (when refused
         (push (format "the default model was refused: %s" refused)
               failures))
       (unless (equal model "glm-5.3-flash")
         (push (format "the default model is %S and the cheap model is glm-5.3-flash"
                       model)
               failures)))))
  ;; 2. a model that is not cheap, with no owner naming it.
  (yeah-check--with-env
   '(("YEAH_TEST_MODEL" . "glm-4.6")
     ("YEAH_BENCH_MODEL_NAMED_BY_OWNER" . nil))
   (lambda ()
     (let ((refused nil))
       (condition-case err
           (yeah-bench--validate-model)
         (error (setq refused (error-message-string err))))
       (unless (and refused
                    (string-match-p "not the cheap model" refused)
                    (string-match-p "YEAH_BENCH_MODEL_NAMED_BY_OWNER" refused))
         (push (format "a model the owner did not name was refused with %S"
                       (or refused "no refusal"))
               failures)))))
  ;; 3. a model the owner named for the run.
  (yeah-check--with-env
   '(("YEAH_TEST_MODEL" . "glm-4.6")
     ("YEAH_BENCH_MODEL_NAMED_BY_OWNER" . "1"))
   (lambda ()
     (let ((model nil))
       (condition-case err
           (setq model (yeah-bench--validate-model))
         (error (push (format "a model the owner named was refused: %s"
                              (error-message-string err))
                      failures)))
       (unless (equal model "glm-4.6")
         (push (format "the named model came back as %S" model) failures)))))
  ;; 4. the runner itself refuses before it measures.
  (yeah-check--with-env
   '(("YEAH_TEST_MODEL" . "glm-4.6")
     ("YEAH_BENCH_MODEL_NAMED_BY_OWNER" . nil)
     ("YEAH_TEST_KEY" . nil))
   (lambda ()
     (let* ((emacs (concat invocation-directory invocation-name))
            (buffer (generate-new-buffer " *bench-model-run*"))
            (exit nil))
       (setq exit (call-process emacs nil buffer nil
                                "-Q" "--batch"
                                "-L" (expand-file-name "lib" (yeah-check--root))
                                "-l" (expand-file-name "bench/run-bench.el"
                                                       (yeah-check--root))
                                "--" "--run"))
       (let ((text (with-current-buffer buffer
                     (prog1 (buffer-string)
                       (kill-buffer buffer)))))
         (unless (and (= exit 2)
                      (string-match-p "not the cheap model" text))
           (push (format "the runner answered %S on a model the owner did not name: %s"
                         exit
                         (string-trim (or text "")))
                 failures))))))
  (dolist (failure failures)
    (message "bench-model: %s" failure))
  (if failures
      (kill-emacs 1)
    (message "check: the benchmark runs on the cheap model")
    (kill-emacs 0)))

;;; check-the-bench-runs-on-the-cheap-model.el ends here
