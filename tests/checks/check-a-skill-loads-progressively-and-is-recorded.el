;;; check-a-skill-loads-progressively-and-is-recorded.el --- skills -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The skill road of the kernel: a session sees only the catalog of a
;; skill, a model that asks for the skill reads its instructions, the
;; instructions name a resource, the model reads that resource as a
;; file, and the journal records both calls.  Nothing is executed.
;;
;; Exit codes: 0 -- the road runs; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-builtins)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-skill)
(require 'yeah-turn)

(defvar yeah-check--skill-failures nil
  "What the skill road got wrong.")

(defvar yeah-check--skill-prompt nil
  "The first prompt the model saw.")

(defvar yeah-check--skill-result nil
  "The result the skill tool returned to the model.")

(defun yeah-check--skill-fail (format-string &rest args)
  "Record one failure of the skill road, formatted by FORMAT-STRING."
  (push (apply #'format format-string args)
        yeah-check--skill-failures))

(defun yeah-check--skill-write (path text)
  "Write TEXT to PATH."
  (make-directory (file-name-directory path) t)
  (with-temp-buffer
    (insert text)
    (write-region (point-min) (point-max) path nil 'silent)))

(defun yeah-check--skill-root ()
  "Return a project root with one skill and one read-only resource."
  (let ((root (make-temp-file "yeah-skill-check" t)))
    (let ((skill-root (expand-file-name ".agents/skills/test-skill" root)))
      (yeah-check--skill-write
       (expand-file-name "SKILL.md" skill-root)
       "---\nname: test-skill\ndescription: Use this skill when the check asks for the note.\n---\nRead the note and answer with its text.\n")
      (yeah-check--skill-write
       (expand-file-name "references/note.md" skill-root)
       "the note says: hello"))
    root))

(defvar yeah-check--skill-step 0
  "The step of the walk the transport is on.")

(defun yeah-check--skill-transport ()
  "Return the transport of the skill road."
  (lambda (prompt callback)
    (when (zerop yeah-check--skill-step)
      (setq yeah-check--skill-prompt prompt))
    (setq yeah-check--skill-step (1+ yeah-check--skill-step))
    (cond
     ((= yeah-check--skill-step 1)
      (funcall callback
               (list 'tool-call
                     (list (list :name "skill")
                           (list "test-skill")
                           (lambda (value)
                             (setq yeah-check--skill-result value)
                             (funcall callback "next"))))))
     ((= yeah-check--skill-step 2)
      (funcall callback
               (list 'tool-call
                     (list (list :name "read")
                           (list (expand-file-name
                                  ".agents/skills/test-skill/references/note.md"
                                  (plist-get (yeah-skill-find "test-skill")
                                             :root)))
                           (lambda (_value)
                             (funcall callback "next"))))))
     (t
      (funcall callback
               (list 'tool-call
                     (list (list :name "finish")
                           (list "the skill road is done")
                           (lambda (_value)
                             (funcall callback "done")))))))))

(let ((root (yeah-check--skill-root))
      (turn nil))
  (unwind-protect
      (let* ((directories (list (expand-file-name ".agents/skills" root)))
             (yeah-skill-directories directories)
             (session (yeah-session-open "skill-road" root))
             (catalog (yeah-skill-catalog root directories))
             (transport (yeah-check--skill-transport))
             (answerer (lambda (request)
                         (yeah-approval-profile-decision "plan" request))))
        (setq turn (yeah-turn-run session "use the skill"
                                  transport answerer
                                  nil nil nil nil nil nil nil nil nil nil
                                  catalog))
        (let ((deadline (+ (float-time) 30)))
          (while (and (not (yeah-turn-done turn))
                      (< (float-time) deadline))
            (sit-for 0.05)))
        (unless (yeah-turn-done turn)
          (yeah-check--skill-fail "the run did not end in 30 seconds"))
        (unless (eq 'completed (yeah-turn-state turn))
          (yeah-check--skill-fail "the run ended in the state %S, not completed"
                                  (yeah-turn-state turn)))
        (unless (and (stringp yeah-check--skill-prompt)
                     (string-match-p "test-skill" yeah-check--skill-prompt)
                     (string-match-p "Use this skill" yeah-check--skill-prompt))
          (yeah-check--skill-fail
           "the first prompt did not carry the catalog of the skill"))
        (when (and (stringp yeah-check--skill-prompt)
                   (string-match-p "Read the note and answer"
                                   yeah-check--skill-prompt))
          (yeah-check--skill-fail
           "the first prompt carried the instructions of the skill"))
        (unless (and (stringp yeah-check--skill-result)
                     (string-match-p "Read the note and answer"
                                     yeah-check--skill-result)
                     (string-match-p "references/note.md"
                                     yeah-check--skill-result))
          (yeah-check--skill-fail
           "the skill tool did not return the instructions and the resource: %S"
           yeah-check--skill-result))
        (let* ((session (yeah-turn-session turn))
               (records (yeah-session-records session))
               (ends (cl-remove-if-not
                      (lambda (record)
                        (equal (plist-get record :type) "tool-end"))
                      records)))
          (unless (cl-find "skill" ends
                           :key (lambda (record) (plist-get record :tool))
                           :test #'equal)
            (yeah-check--skill-fail "the journal holds no skill call"))
          (unless (cl-find "read" ends
                           :key (lambda (record) (plist-get record :tool))
                           :test #'equal)
            (yeah-check--skill-fail "the journal holds no read of the resource")))
        (when yeah-check--skill-failures
          (dolist (failure (nreverse yeah-check--skill-failures))
            (princ (format "the skill road failed: %s\n" failure)))
          (kill-emacs 1))
        (princ "the skill road loads progressively and is recorded\n")
        (kill-emacs 0))
    (ignore-errors (delete-directory root t))))

;;; check-a-skill-loads-progressively-and-is-recorded.el ends here
