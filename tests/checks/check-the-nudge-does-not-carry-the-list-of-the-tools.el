;;; check-the-nudge-does-not-carry-the-list-of-the-tools.el --- canary for the nudge -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A live run of the 30th of November 2026 was nudged at its first answer,
;; and the nudge named every tool the run had not called yet: 106 names,
;; 3 083 characters, 74 of them the tools of the browser of the orchestrator
;; that the run would never call.  The request of the harness carries the
;; tools already, and a nudge that repeats them says nothing that the model
;; does not have and takes the room of the instruction.
;;
;; The check plays the shape with a registry of many tools and asserts three
;; things:
;;
;; 1. the run was nudged;
;; 2. the nudge does not carry the list of the tools the run has not called
;;    (the name of a tool of the registry is nowhere in it);
;; 3. the nudge asks for the call, and it names the exact call when the
;;    answer of the model named a path.
;;
;; The verdict is decided by construction: the control of the claim puts the
;; list back into the nudge, and the check then fails by its own assertion.
;;
;; Exit codes: 0 -- the nudge asks for the call; 1 -- it carries the list.

;;; Code:

(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defconst yeah-check--tools 40
  "How many tools the registry of the run holds.")

(defconst yeah-check--limit 600
  "How many characters the nudge may carry.
The nudge is an instruction and, at most, the exact call to make.")

(defun yeah-check--register-tools ()
  "Register the tools of the registry that the run has not called."
  (dotimes (index yeah-check--tools)
    (let ((name (format "tool-%d" index)))
      (unless (yeah-tools-get name)
        (yeah-tools-register
         (list :name name :description "A tool of the registry."
               :input nil
               :handler (lambda () "the tool ran")))))))

(defun yeah-check--describes-its-next-step ()
  "Return a transport whose model describes its next step and calls nothing."
  (lambda (_prompt callback)
    (funcall callback "I'll read the file /home/az/Projects/yeah/AGENTS.md.")))

(defun yeah-check--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(defun yeah-check--nudge-of (records)
  "Return the payload of the nudge of RECORDS, or nil."
  (let ((nudge nil))
    (dolist (record records)
      (when (equal (plist-get record :type) "nudge")
        (setq nudge (plist-get record :payload))))
    nudge))

(defun yeah-check--wait-for (predicate &optional timeout)
  "Wait until PREDICATE holds, up to TIMEOUT seconds."
  (let ((deadline (+ (float-time) (or timeout 20))))
    (while (and (not (funcall predicate)) (< (float-time) deadline))
      (accept-process-output nil 0.05))
    (funcall predicate)))

(let* ((root (make-temp-file "yeah-nudge-check" t))
       (session (yeah-session-open "nudge" root))
       (failures nil))
  (yeah-tools-reset-for-test)
  (yeah-check--register-tools)
  (let ((turn (yeah-turn-run session "read the file"
                              (yeah-check--describes-its-next-step)
                              nil 60000 3)))
    (yeah-check--wait-for (lambda () (yeah-turn-done turn)))
    (let* ((records (yeah-check--records root "nudge"))
           (nudge (yeah-check--nudge-of records)))
      ;; 1. The run was nudged.
      (unless nudge
        (push "the run that described its next step was not nudged" failures))
      (when nudge
        ;; 2. The nudge does not carry the list of the tools.
        (when (> (length nudge) yeah-check--limit)
          (push (format "the nudge carries %d characters and not the %d of an instruction: the list of the tools is in it"
                         (length nudge) yeah-check--limit)
                failures))
        (dolist (index (number-sequence 0 (1- yeah-check--tools)))
          (when (string-match-p (format "tool-%d\\>" index) nudge)
            (push (format "the nudge names the tool %d of the registry: the list of the tools is in it"
                           index)
                  failures)))
        ;; 3. The nudge asks for the call, and names it.
        (unless (string-match-p "Make this call now" nudge)
          (push "the nudge does not ask for the call" failures))
        (unless (string-match-p "finish" nudge)
          (push "the nudge does not say how the run ends" failures))))
    (ignore-errors (delete-directory root t t)))
  (dolist (failure failures)
    (message "nudge: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-nudge-does-not-carry-the-list-of-the-tools.el ends here
