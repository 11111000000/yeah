;;; check-the-live-driver-holds-the-chain.el --- the batch driver waits the chain -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The live road of 2026-12-31: a hand-rolled batch driver exited after
;; the first turn, and 33 of 33 continuations the controller queued
;; died with the process -- three journals marked `session-orphaned'.
;; This check holds the tree driver to its contract: run one task whose
;; first turn calls the real `handoff' tool, on a FAKE transport, and
;; the driver must stay for the continuation and answer exit 0 only on
;; a chain that ended `completed'.  No network is touched.
;;
;; Control: binding `live-task-driver--wait-chain' to the walk-away -- a
;; function that names the first turn and stops -- must red the check:
;; the driver answers exit 1 and names `handed-off', not the chain.
;; A control that does not bite proves nothing.
;;
;; Exit codes: 0 -- the driver held the chain and the walk-away bit;
;; 1 -- it did not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-control)
(require 'yeah-input)
(require 'yeah-session)
(require 'yeah-turn)

(load (expand-file-name
       "scripts/live-task-driver.el"
       (locate-dominating-file default-directory "scripts/dev")))

(defun yeah-check--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(defun yeah-check--of-type (records type)
  "Return the records of TYPE in RECORDS."
  (cl-remove-if-not (lambda (record) (equal type (plist-get record :type)))
                    records))

(let* ((failures nil)
       (root (make-temp-file "yeah-live-driver" t))
       (yeah-input-directory root)
       (outbuf (generate-new-buffer " *live-driver-out*"))
       (asks 0)
       ;; The fake model: the first run calls the real handoff tool,
       ;; the continuation answers in words.
       (transport
        (lambda (_prompt callback)
          (setq asks (1+ asks))
          (if (= asks 1)
              (funcall callback
                       (list 'tool-call
                             (list (list :name "handoff")
                                   (list "the survey of the module is done"
                                         "write the report of the module"
                                         "the module map: lib/yeah-turn.el owns the loop"
                                         "the report may name a file that moves")
                                   nil)))
            (funcall callback
                     "The report of the module is written, and the task is done.")))))
  (unwind-protect
      (let* ((result (with-current-buffer outbuf
                       (let ((standard-output outbuf))
                         (live-task-driver--run
                          :name "live-driver-chain"
                          :session-root root
                          :cwd root
                          :task "do the large task"
                          :transport transport
                          :timeout 20))))
             (exit (plist-get result :exit))
             (out (with-current-buffer outbuf (buffer-string)))
             (records (yeah-check--records root "live-driver-chain"))
             (turn-ends (yeah-check--of-type records "turn-end"))
             (states (mapcar (lambda (record) (plist-get record :state))
                             turn-ends)))
        ;; The driver held: the first turn handed off, the continuation
        ;; ran under the same process, and the chain ended completed.
        (unless (and (= 2 (length turn-ends))
                     (equal states (list "handed-off" "completed")))
          (push (format "the chain of the journal reads %S, expected (handed-off completed)"
                        states)
                failures))
        (unless (eq exit 0)
          (push (format "the driver answered exit %S, expected 0" exit)
                failures))
        (unless (string-match-p "SUMMARY session=live-driver-chain state=completed wall=" out)
          (push "the driver printed no completed SUMMARY line" failures))
        (unless (cl-find-if
                 (lambda (record)
                   (and (equal "assistant-message" (plist-get record :type))
                        (string-match-p "the task is done"
                                        (or (plist-get record :payload) ""))))
                 records)
          (push "the person never read the answer of the continuation" failures))
        ;; The control: the walk-away of 2026-12-31 -- a driver that
        ;; names the first turn and stops.  It must answer exit 1 with
        ;; `handed-off', and the check must see it fail.
        (setq asks 0)
        (let ((controlled (cl-letf (((symbol-function 'live-task-driver--wait-chain)
                                     (lambda (&rest _) 'handed-off)))
                            (with-current-buffer outbuf
                              (let ((standard-output outbuf))
                                (live-task-driver--run
                                 :name "live-driver-walkaway"
                                 :session-root root
                                 :cwd root
                                 :task "do the large task"
                                 :transport transport
                                 :timeout 20))))))
          (unless (= 1 (plist-get controlled :exit))
            (push (format "the walk-away control answered exit %S, expected 1"
                          (plist-get controlled :exit))
                  failures))
          (unless (eq 'handed-off (plist-get controlled :state))
            (push "the walk-away control did not name handed-off" failures)))
        (dolist (failure (nreverse failures))
          (princ (format "FINDING %s\n" failure)))
        (kill-emacs (if failures 1 0)))
    ;; The controlled pass may have left a live continuation behind:
    ;; a check that leaks a run into the next one is not evidence.
    (when-let* ((run (and (boundp 'live-task-driver--control)
                          live-task-driver--control
                          (yeah-control-active-turn live-task-driver--control))))
      (unless (yeah-turn-done run)
        (ignore-errors (yeah-turn-cancel run "the check is over"))))
    (kill-buffer outbuf)))

;;; check-the-live-driver-holds-the-chain.el ends here
