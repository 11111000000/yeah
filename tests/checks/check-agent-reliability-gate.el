;;; check-agent-reliability-gate.el --- the reliability road, end to end -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The unit suite was green while the live run of 2026-12-30 died seven
;; times: the suite checks the pieces, and the road is the pieces
;; together.  This check runs the road twice on a fake model and holds
;; the five contracts of the reliability plan:
;;
;; 1. one writer per task: a lease refuses a second writer;
;; 2. no handoff validation error: a spent handoff with an oversized
;;    next step settles with a compacted field;
;; 3. no service kill: the stop refuses a live turn and gives the exit
;;    hook its grace;
;; 4. a terminal record: every synthetic run ends `completed';
;; 5. the answer delivered once: one assistant-message, one finish.
;;
;; The model is a FAKE: no network is touched.  Exit codes: 0 — the road
;; holds; 1 — it does not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-handoff)
(require 'yeah-lease)
(require 'yeah-service)
(require 'yeah-session)
(require 'yeah-turn)

(defun yeah-check-arg--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents
     (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line)
              (condition-case nil
                  (json-parse-string line :object-type 'plist)
                (error nil)))
            (split-string (buffer-string) "\n" t))))

(defun yeah-check-arg--run (root name)
  "Run one synthetic task in ROOT under NAME and return the failures."
  (let* ((session (yeah-session-open name root))
         (asks 0)
         (failures nil)
         (turn
          (yeah-turn-run
           session "do the small task"
           (lambda (_prompt callback)
             (setq asks (1+ asks))
             (funcall callback
                      (list 'tool-call
                            (list (list :name "finish")
                                  (list "the report of the task"
                                        "the answer the person reads, long enough to be words")
                                  nil))))
           nil 60000 3)))
    (let ((deadline (+ (float-time) 10)))
      (while (and (not (yeah-turn-done turn)) (< (float-time) deadline))
        (accept-process-output nil 0.02)))
    (unless (eq 'completed (yeah-turn-state turn))
      (push (format "%s: the run ended in %S, not completed"
                    name (yeah-turn-state turn))
            failures))
    (let* ((records (yeah-check-arg--records root name))
           (messages (cl-remove-if-not
                      (lambda (record)
                        (equal "assistant-message" (plist-get record :type)))
                      records))
           (finishes (cl-remove-if-not
                      (lambda (record)
                        (equal "finish" (plist-get record :type)))
                      records))
           (errors (cl-remove-if-not
                    (lambda (record)
                      (equal "error" (plist-get record :type)))
                      records)))
      (unless (= 1 (length messages))
        (push (format "%s: %d assistant-message records, not one"
                      name (length messages))
              failures))
      (unless (= 1 (length finishes))
        (push (format "%s: %d finish records, not one"
                      name (length finishes))
              failures))
      (when errors
        (push (format "%s: the journal holds an error record: %S"
                      name (plist-get (car errors) :payload))
              failures))
      (when (and (= 1 (length messages))
                 (not (equal "the answer the person reads, long enough to be words"
                             (plist-get (car messages) :payload))))
        (push (format "%s: the delivered answer is not the answer of the finish"
                      name)
              failures)))
    failures))

(defun yeah-check-arg--lease ()
  "Return the failures of the one-writer contract."
  (let* ((root (make-temp-file "yeah-gate-lease-" t))
         (yeah-data-home root)
         (key (yeah-lease-key root "the same task"))
         (owner (list :pid (emacs-pid) :session "gate-a"))
         (lease (yeah-lease-acquire key owner))
         (failures nil))
    (unwind-protect
        (progn
          (condition-case nil
              (progn
                (yeah-lease-acquire key
                                    (list :pid (emacs-pid) :session "gate-b"))
                (push "a second writer of the same task was allowed" failures))
            (user-error nil)))
      (yeah-lease-release lease)
      (ignore-errors (delete-directory root t)))
    failures))

(defun yeah-check-arg--handoff ()
  "Return the failures of the spent handoff contract."
  (let* ((root (make-temp-file "yeah-gate-handoff-" t))
         (yeah-handoff--dump-directory root)
         (next (make-string 1100 ?n))
         (failures nil))
    (unwind-protect
        (let ((result (let ((yeah-turn--output-budget-spent-dyn t))
                         (yeah-handoff-tool "the survey" next "the map" "none"))))
          (unless (yeah-result-success-p result)
            (push "the spent handoff was refused" failures))
          (let* ((metadata (plist-get result :metadata))
                 (handoff (plist-get metadata :handoff))
                 (field (plist-get handoff :next_step)))
            (unless (and (stringp field) (<= (length field) 1024))
              (push (format "the normalized next step is %S characters, not at most 1024"
                            (length field))
                    failures))
            (unless (and (stringp field)
                         (string-match-p "was saved by the kernel" field))
              (push "the normalized next step does not name the kernel file"
                    failures))))
      (ignore-errors (delete-directory root t)))
    failures))

(defun yeah-check-arg--service-stop ()
  "Return the failures of the service-stop contract."
  (let ((failures nil))
    (unless (>= yeah-service-stop-timeout 15)
      (push (format "the stop grace is %s seconds, not fifteen"
                    yeah-service-stop-timeout)
            failures))
    (unless (> yeah-service-stop-drain-timeout 0)
      (push "the stop does not wait for a live turn" failures))
    failures))

(let ((failures nil)
      (root (make-temp-file "yeah-gate-" t)))
  (unwind-protect
      (progn
        (setq failures (append (yeah-check-arg--run root "gate-run-1")
                               (yeah-check-arg--run root "gate-run-2")
                               (yeah-check-arg--lease)
                               (yeah-check-arg--handoff)
                               (yeah-check-arg--service-stop)))
        (dolist (failure failures)
          (message "agent-reliability-gate: %s" failure))
        (if failures
            (kill-emacs 1)
          (message "agent-reliability-gate: two runs, one writer, one handoff, one stop, one answer each")
          (kill-emacs 0)))
    (ignore-errors (delete-directory root t))))

;;; check-agent-reliability-gate.el ends here
