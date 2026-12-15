;;; check-the-editor-sees-the-handoff-chain.el --- the editor reads a handoff chain -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A canary, not a suite: it drives a real controller with a FAKE
;; transport -- the first run calls the real `handoff' tool, the
;; continuation answers in words -- and then asks the editor what it
;; saw.  The editor is `yeah-ui-view', the projection of the records
;; of the journal, and the canary expects it to show the chain:
;;
;; (a) the pending inputs of the projection are empty;
;; (b) the projection names the queued continuation, "micro-run 1 queued";
;; (c) the projection names the handed-off turn, "turn handed off to
;;     the next micro-run";
;; (d) the journal holds the handoff event.
;;
;; The chain itself is the ground truth: a chain that does not settle
;; -- no handoff event, no handed-off turn, no completed continuation
;; -- reds the check.  An element the projection does not give is a
;; FINDING: the canary reports it and leaves `yeah-ui.el' to its own
;; pass, it does not repair the projection here.
;;
;; Exit codes: 0 -- the chain settled and the findings are on the
;; record; 1 -- the chain itself broke.

;;; Code:

(require 'cl-lib)
(require 'yeah-control)
(require 'yeah-events)
(require 'yeah-input)
(require 'yeah-session)
(require 'cl-lib)
(require 'yeah-builtins)
(require 'yeah-control)
(require 'yeah-events)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)
(require 'yeah-ui)

(defun yeah-check--pending-count (control)
  "Return the number of pending asks CONTROL holds."
  (cl-count-if (lambda (input) (eq 'ask (plist-get input :kind)))
               (yeah-control-pending control)))

(defun yeah-check--wait (control)
  "Wait until the controller of the check is idle, or twenty seconds pass."
  (let ((deadline (+ (float-time) 20)))
    (while (and (or (yeah-control-active-turn control)
                    (/= 0 (yeah-check--pending-count control)))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(defun yeah-check--texts (object)
  "Return every string OBJECT carries under a :text key, at any depth."
  (let ((texts nil))
    (cl-labels ((walk (node)
                  (cond
                   ((consp node)
                    (let ((value (plist-get node :text)))
                      (when (stringp value)
                        (push value texts)))
                    (dolist (part node)
                      (walk part)))
                   ((vectorp node)
                    (dolist (part (append node nil))
                      (walk part))))))
      (walk object))
    (nreverse texts)))

(let* ((failures nil)
       (findings nil)
       (root (make-temp-file "yeah-editor-chain" t))
       (yeah-input-directory root)
       (session (yeah-session-open "editor-chain" root))
       (asks 0)
       ;; The fake model: the first run calls the real handoff tool, the
       ;; continuation answers in words and the unsupervised run ends
       ;; completed on them.  No network is touched.
       (transport
        (lambda (_prompt callback)
          (setq asks (1+ asks))
          (cond
           ((= asks 1)
            (funcall callback
                     (list 'tool-call
                           (list (list :name "handoff")
                                 (list "the survey of the module is done"
                                       "write the report of the module"
                                       "the module map: lib/yeah-turn.el owns the loop"
                                       "the report may name a file that moves")
                                 nil))))
           (t
            (funcall callback
                     "The report of the module is written, and the task is done.")))))
       (control (yeah-control-new session transport nil 60000 0)))
  (unwind-protect
      (progn
        ;; One submission from the person: the whole chain follows.
        (yeah-control-submit control "do the large task")
        (yeah-check--wait control)
        (when-let* ((run (yeah-control-active-turn control)))
          (unless (yeah-turn-done run)
            (ignore-errors (yeah-turn-cancel run "the check is over"))))
        (let* ((records (yeah-session-records session))
               (projection (yeah-ui-view records))
               (pending (plist-get projection :pending-inputs))
               (texts (yeah-check--texts projection))
               (handoffs (cl-remove-if-not
                          (lambda (record)
                            (equal "handoff" (plist-get record :type)))
                          records))
               (turn-ends (cl-remove-if-not
                           (lambda (record)
                             (equal "turn-end" (plist-get record :type)))
                           records)))
          ;; The chain is the ground truth: the first run handed off,
          ;; the journal holds the event, the continuation completed.
          (unless (= 1 (length handoffs))
            (push (format "the journal holds %d handoff events, expected 1"
                          (length handoffs))
                  failures))
          (unless (cl-find-if
                   (lambda (record) (equal "handed-off" (plist-get record :state)))
                   turn-ends)
            (push "no turn ended handed-off" failures))
          (unless (cl-find-if
                   (lambda (record) (equal "completed" (plist-get record :state)))
                   turn-ends)
            (push "the continuation did not end completed" failures))
          (unless (= 0 (yeah-check--pending-count control))
            (push "the control still holds a pending ask after the chain"
                  failures))
          ;; (a) the queue of the editor is empty after the chain
          (if (null (plist-member projection :pending-inputs))
              (push "the projection does not carry a :pending-inputs key"
                    findings)
            (unless (= 0 (length pending))
              (push (format "the editor still shows %d pending inputs after the chain"
                            (length pending))
                    failures)))
          ;; (b) the editor names the queued continuation
          (unless (cl-some (lambda (text)
                             (string-match-p "micro-run 1 queued" text))
                           texts)
            (push "the projection does not name \"micro-run 1 queued\""
                  findings))
          ;; (c) the editor names the handed-off turn
          (unless (cl-some (lambda (text)
                             (string-match-p
                              "turn handed off to the next micro-run" text))
                           texts)
            (push (concat "the projection does not name"
                          " \"turn handed off to the next micro-run\"")
                  findings))
          ;; The findings report names what the editor gave, so a
          ;; finding reads as a report and not as a guess.
          (message "editor-chain: the fake model answered %d times" asks)
          (if projection
              (message "editor-chain: the projection answers the keys %S"
                       (cl-loop for key in projection by #'cddr
                                collect key))
            (push "yeah-ui-view returned nil, the editor sees nothing"
                  findings))
          (message "editor-chain: the projection carries %d text blocks"
                   (length texts))
          (dolist (text texts)
            (message "editor-chain: text: %s" text))))
    (when-let* ((run (yeah-control-active-turn control)))
      (ignore-errors (yeah-turn-cancel run "the check is over")))
    (ignore-errors (delete-directory root t)))
  (dolist (finding findings)
    (message "editor-chain finding: %s" finding))
  (dolist (failure failures)
    (message "editor-chain: %s" failure))
  (message "editor-chain: %d findings, %d failures"
           (length findings) (length failures))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-editor-sees-the-handoff-chain.el ends here
