;;; test-yeah-turn-usage-names-served-model.el --- usage attests the served model -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; Wave i295: the transport's served model is attested per request.  The
;; `session-model' record names the client's choice and the prompt line is
;; built from the same state, but neither named the model the transport
;; really answered with -- "I am qwen4-max" is a fact about configuration,
;; not about the weights that served.  The vocabulary had `model-fallback'
;; yet a fallback left no per-request trace in the usage record.  These
;; tests drive runs on fake transports and hold the journal to what it
;; must say: the usage record names the model that answered, on a
;; fallback it names the fallback and not the configuration, and a
;; transport that never names its model leaves the field out -- the
;; journal attests what it knows, not what it guesses.

;;; Code:

(require 'cl-lib)
(require 'ert)
(require 'json)
(require 'yeah-session)
(require 'yeah-turn)
(require 'yeah-tools)

(defun yeah-usage-served-test--records (root session-name)
  "Return the parsed journal records of SESSION-NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents (expand-file-name
                           (format "sessions/%s.jsonl" session-name) root))
    (let (records)
      (dolist (line (split-string (buffer-string) "\n" t))
        (when-let* ((parsed (ignore-errors
                              (json-read-from-string line))))
          (push parsed records)))
      (nreverse records))))

(defun yeah-usage-served-test--of-type (records type)
  "Return the RECORDS whose type is TYPE."
  (cl-remove-if-not
   (lambda (r) (equal (alist-get 'type r) type))
   records))

(defun yeah-usage-served-test--allow (_request)
  "An answerer that lets every call through."
  (list :effect :allow :reply :once))

(ert-deftest yeah-turn-usage-names-the-served-model ()
  "The usage record carries the model the transport reported for the
request it bills: the report of the answer, not the model of the session
that was configured when the request left."
  (let* ((root (make-temp-file "yeah-usage-served" t))
         (session (yeah-session-open "usage-served" root))
         (yeah-model--current "configured/model"))
    (unwind-protect
        (let ((turn (yeah-turn-run
                     session "the task"
                     (lambda (_prompt callback)
                       (funcall callback "done"
                                (list :yeah-usage
                                      (list :input 40 :output 8)
                                      :yeah-model "served/model")))
                     #'yeah-usage-served-test--allow nil 0)))
          (should (eq 'completed (yeah-turn-state turn)))
          (let* ((records (yeah-usage-served-test--records root "usage-served"))
                 (usages (yeah-usage-served-test--of-type records "usage")))
            (should (= 1 (length usages)))
            (should (equal "served/model"
                           (alist-get 'model (car usages))))
            (should (not (equal "configured/model"
                                (alist-get 'model (car usages)))))))
      (ignore-errors (delete-directory root t t)))))

(ert-deftest yeah-turn-usage-on-a-fallback-names-the-model-that-answered ()
  "After a fallback the usage record names the fallback that answered,
not the configured model that never did: the walk moves the run to
another backend, and the served model of the request travels with the
report of the transport that served it."
  (let* ((root (make-temp-file "yeah-usage-served" t))
         (session (yeah-session-open "usage-fallback" root))
         (calls 0)
         (transport
          (lambda (_prompt callback)
            (setq calls (1+ calls))
            (if (< calls 3)
                (funcall callback
                         (cons 'error
                               "the provider did not answer within 0.02 seconds")
                         (list :error "the provider did not answer"
                               :yeah-model "primary/model"))
              (if (= calls 3)
                  (funcall callback
                           (cons 'error "the provider sent no bytes")
                           (list :error "the provider sent no bytes"
                                 :transcript-broken t
                                 :yeah-model "primary/model"))
                ;; The fallback answers, bills its tokens, and names itself.
                (funcall callback "the answer from the fallback"
                         (list :yeah-usage (list :input 100 :output 20)
                               :yeah-model "backup/model"))))))
         (yeah-model-backends
          (list (list :name "backup/model" :backend 'backup :model 'backup)))
         (yeah-turn-retry-delays nil)
         (gptel-model 'primary/model)
         (yeah-model--current "primary/model"))
    (unwind-protect
        (let ((turn (yeah-turn-run session "the task" transport
                                   #'yeah-usage-served-test--allow)))
          (cl-loop until (yeah-turn-done turn) do (sit-for 0.05))
          (should (eq 'completed (yeah-turn-state turn)))
          (let* ((records (yeah-usage-served-test--records
                           root "usage-fallback"))
                 (fallback (car (yeah-usage-served-test--of-type
                                 records "model-fallback")))
                 (usages (yeah-usage-served-test--of-type records "usage")))
            (should fallback)
            (should (equal "backup/model" (alist-get 'to fallback)))
            (should (= 1 (length usages)))
            (should (equal "backup/model"
                           (alist-get 'model (car usages))))
            (should (not (equal "primary/model"
                                (alist-get 'model (car usages)))))))
      (ignore-errors (delete-directory root t t)))))

(ert-deftest yeah-turn-usage-omits-the-model-a-transport-never-named ()
  "A transport that names no model writes no attestation: the field is
optional, and the journal attests what it knows, not what it guesses."
  (let* ((root (make-temp-file "yeah-usage-served" t))
         (session (yeah-session-open "usage-silent" root))
         (yeah-model--current "configured/model"))
    (unwind-protect
        (let ((turn (yeah-turn-run
                     session "the task"
                     (lambda (_prompt callback)
                       (funcall callback "done"
                                (list :yeah-usage
                                      (list :input 7 :output 3))))
                     #'yeah-usage-served-test--allow nil 0)))
          (should (eq 'completed (yeah-turn-state turn)))
          (let* ((records (yeah-usage-served-test--records root "usage-silent"))
                 (usages (yeah-usage-served-test--of-type records "usage")))
            (should (= 1 (length usages)))
            (should (equal 7 (alist-get 'input (car usages))))
            ;; The parsed record is read from the file on disk: its
            ;; absence of `model' is the on-disk attestation.  A scan of
            ;; the whole file could not assert it: `usage-summary' names
            ;; its model by contract (wave i276), with "unknown" when no
            ;; transport ever spoke one.
            (should (not (alist-get 'model (car usages))))))
      (ignore-errors (delete-directory root t t)))))

(provide 'test-yeah-turn-usage-names-served-model)
;;; test-yeah-turn-usage-names-served-model.el ends here
