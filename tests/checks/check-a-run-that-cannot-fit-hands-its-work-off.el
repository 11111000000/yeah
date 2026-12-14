;;; check-a-run-that-cannot-fit-hands-its-work-off.el --- the warned budget hands off -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The claim `a-run-that-cannot-fit-hands-its-work-off': a run that
;; cannot fit its output budget hands its work to the next micro-run.
;; The fake model runs one tool whose settled output crosses the
;; warning share of a small budget, asks for another tool after the
;; warning -- the run refuses the call and names the handoff road --
;; and then calls `handoff'.  The journal must hold the handoff record
;; with the frozen fields, the run must end in `handed-off', and a
;; second handoff of one run must not be possible.
;;
;; Control: the claim's control changes the handoff tick to the
;; no-tool-calls tick -- the run then ends completed instead of
;; handed-off and this check reds on the state and on the event.
;;
;; Exit codes: 0 -- the handoff road works; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-builtins)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defconst yeah-check--budget 100
  "The budget of the output tokens of the run of the check.
The warning share of the kernel is 0.8 by default, so the warning
crosses at eighty tokens and the refusal at a hundred.")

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

(defun yeah-check--probe ()
  "Register the tools of the check and allow them."
  (yeah-tools-reset-for-test)
  (yeah-perm-rules-reset-for-test)
  (yeah-tools-register
   (list :name "probe" :description "probe" :input nil
         :handler (lambda () "the output of the probe")))
  ;; The reset re-registers the built-ins, so the handoff is already
  ;; in the registry; the registration is a guard for an older registry.
  (unless (yeah-tools-get "handoff")
    (let ((spec (cl-find-if
                 (lambda (s) (equal "handoff" (plist-get s :name)))
                 (yeah-builtins-specs))))
      (when spec (yeah-tools-register spec))))
  (yeah-perm-rules-add (yeah-perm-rule-make "probe" "*" 'allow))
  (yeah-perm-rules-add (yeah-perm-rule-make "handoff" "*" 'allow)))

(defun yeah-check--run ()
  "Run a turn whose model is warned and hands off, and return the facts."
  (let* ((root (make-temp-file "yeah-hands-off" t))
         (session (yeah-session-open "hands-off" root))
         (asks 0)
         (callback nil)
         ;; ANSWER is the fake model: the continue of the tool call
         ;; asks again where the result lands, the way a provider reads
         ;; the result where it asked for the work.
         (answer nil)
         (turn nil))
    (yeah-check--probe)
    (setq answer
          (lambda ()
            (setq asks (1+ asks))
            (cond
             ;; The first ask: a tool whose settled output crosses the
             ;; warning share (90 of 100).  The continue asks again.
             ((= asks 1)
              (funcall callback
                       (list 'tool-call
                             (list (list :name "probe")
                                   (list)
                                   (lambda (_value)
                                     (run-at-time
                                      0 nil
                                      (lambda () (funcall answer))))))
                       (list :yeah-usage (list :input 10 :output 90))))
             ;; The second ask: the model asks for another tool after
             ;; the warning -- the guard refuses it and names the
             ;; handoff road.
             ((= asks 2)
              (funcall callback
                       (list 'tool-call
                             (list (list :name "probe") (list) nil))))
             ;; The third ask: the handoff ends the run.
             (t
              (funcall callback
                       (list 'tool-call
                             (list (list :name "handoff")
                                   (list "the survey of the module is done"
                                         "write the report of the module"
                                         "the module map: lib/yeah-turn.el owns the loop"
                                         "the report may name a file that moves")
                                   nil)))))))
    (setq turn
          (yeah-turn-run session "do the large task"
                         (lambda (_prompt cb)
                           (setq callback cb)
                           (funcall answer))
                         nil 60000 0 nil nil nil nil nil nil nil nil nil
                         yeah-check--budget))
    (let ((deadline (+ (float-time) 20)))
      (while (and (not (yeah-turn-done turn)) (< (float-time) deadline))
        (accept-process-output nil 0.02)))
    (let ((result (list :state (yeah-turn-state turn)
                        :done (yeah-turn-done turn)
                        :asks asks
                        :records (yeah-check--records root "hands-off"))))
      (unless (yeah-turn-done turn)
        (ignore-errors (yeah-turn-cancel turn "the check is over")))
      (ignore-errors (delete-directory root t))
      result)))

(let* ((result (yeah-check--run))
       (records (plist-get result :records))
       (handoffs (yeah-check--of-type records "handoff"))
       (turn-ends (yeah-check--of-type records "turn-end"))
       (refused (cl-find-if
                 (lambda (record)
                   (and (equal "probe" (plist-get record :tool))
                        (eq (plist-get record :ok) :false)))
                 (yeah-check--of-type records "tool-end")))
       (failures nil))
  (unless (eq 'handed-off (plist-get result :state))
    (push (format "the run ended %S, expected handed-off"
                  (plist-get result :state))
          failures))
  (unless (plist-get result :done)
    (push "the run did not end" failures))
  (unless (= 1 (length handoffs))
    (push (format "the journal holds %d handoff records, expected 1"
                  (length handoffs))
          failures))
  (when handoffs
    (let ((handoff (car handoffs)))
      (dolist (field '(:summary :next_step :state :remaining_risk
                      :depth :parent_input_id))
        (unless (plist-member handoff field)
          (push (format "the handoff record misses %S" field) failures)))))
  (unless (cl-find-if
           (lambda (record) (equal "handed-off" (plist-get record :state)))
           turn-ends)
    (push "no turn-end names handed-off" failures))
  (unless refused
    (push "the tool after the warning was not refused" failures))
  (when refused
    (unless (string-match-p "handoff" (or (plist-get refused :payload) ""))
      (push "the refusal does not name the handoff road" failures)))
  (dolist (failure failures)
    (message "hands-off: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-run-that-cannot-fit-hands-its-work-off.el ends here
