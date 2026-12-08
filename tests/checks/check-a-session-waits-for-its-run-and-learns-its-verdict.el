;;; check-a-session-waits-for-its-run-and-learns-its-verdict.el --- the verdict of a run reaches the session -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The road of the verdict of a run.  The live session of 2026-12-08
;; started the method, the method finished green in 262 seconds, and the
;; session never learned it: the call of the command had handed the job
;; over, nothing waited for the end of the job, and the model escaped
;; into a detached process and a loop of sleep-and-tail polls whose
;; liveness check matched its own command line.
;;
;; The road checked here is the whole one, on a scripted session:
;;
;; 1. The model starts a quiet command that outlives the wait of the
;;    call; the call answers with the handle of the job and not with
;;    the output of a command that has not finished.
;; 2. The model waits for the end of the job with `job-wait'.
;; 3. The settlement of the job answers the wait: the exit code, the
;;    state and the output of the run reach the model, and the journal
;;    records the verdict in the tool-end of the wait.
;;
;; No model is asked and no network is touched.  The command of the
;; check sleeps two seconds and exits with the code 7 on purpose: the
;; subject of the road is a run that is quiet on its pipe while it
;; works, and the model that waits for it holds no command that sleeps.
;;
;; Exit codes: 0 -- the verdict reached the session; 1 -- it did not.

;;; Code:

(require 'cl-lib)
(require 'yeah-builtins)
(require 'yeah-perm)
(require 'yeah-process)
(require 'yeah-session)
(require 'yeah-turn)

(defvar yeah-check--wait-step 0
  "The step of the road the transport is on.")

(defvar yeah-check--wait-bash-result nil
  "The answer the call of the command gave the model.")

(defvar yeah-check--wait-job-id nil
  "The id of the job the answer of the call named.")

(defvar yeah-check--wait-result nil
  "The answer the wait gave the model.")

(defvar yeah-check--failures nil
  "The ways in which the verdict did not reach the session.")

(defun yeah-check--wait-fail (format-string &rest args)
  "Record one failure of the road, formatted by FORMAT-STRING."
  (push (apply #'format format-string args)
        yeah-check--failures))

(defun yeah-check--wait-transport ()
  "Return the transport of the road of the verdict."
  (lambda (_prompt callback)
    (setq yeah-check--wait-step (1+ yeah-check--wait-step))
    (cond
     ((= yeah-check--wait-step 1)
      (funcall callback
               (list 'tool-call
                     (list (list :name "bash")
                           (list "sleep 2; printf 'verdict: green\\n'; exit 7"
                                 30
                                 default-directory)
                           (lambda (value)
                             (setq yeah-check--wait-bash-result value)
                             (setq yeah-check--wait-job-id
                                   (and (string-match "job-[0-9]+" value)
                                        (match-string 0 value)))
                             (funcall callback "next"))))))
     ((= yeah-check--wait-step 2)
      (funcall callback
               (list 'tool-call
                     (list (list :name "job-wait")
                           (list yeah-check--wait-job-id 10)
                           (lambda (value)
                             (setq yeah-check--wait-result value)
                             (funcall callback "next"))))))
     (t
      (funcall callback
               (list 'tool-call
                     (list (list :name "finish")
                           (list "the verdict reached the session")
                           (lambda (_value)
                             (funcall callback "done")))))))))

(let ((root (make-temp-file "yeah-wait-check" t))
      (turn nil))
  (unwind-protect
      (let* ((yeah-process--call-wait 1)
             (session (yeah-session-open "wait-road" root))
             (transport (yeah-check--wait-transport))
             (answerer (lambda (request)
                         (yeah-approval-profile-decision "auto" request))))
        (setq turn (yeah-turn-run session "run the check and learn its verdict"
                                  transport answerer
                                  nil nil nil nil nil 30 nil nil nil nil nil))
        (let ((deadline (+ (float-time) 30)))
          (while (and (not (yeah-turn-done turn))
                      (< (float-time) deadline))
            (sit-for 0.05)))
        (unless (yeah-turn-done turn)
          (yeah-check--wait-fail "the run did not end in 30 seconds"))
        (unless (eq 'completed (yeah-turn-state turn))
          (yeah-check--wait-fail "the run ended in the state %S, not completed"
                                  (yeah-turn-state turn)))
        (unless (and (stringp yeah-check--wait-bash-result)
                     (string-match-p "still running"
                                     yeah-check--wait-bash-result))
          (yeah-check--wait-fail
           "the call of the quiet command did not hand the job over: %S"
           yeah-check--wait-bash-result))
        (unless (and (stringp yeah-check--wait-job-id)
                     (string-match-p "job-" yeah-check--wait-job-id))
          (yeah-check--wait-fail
           "the answer of the call did not name the id of the job"))
        (unless (stringp yeah-check--wait-result)
          (yeah-check--wait-fail
           "the wait did not answer with a result: %S"
           yeah-check--wait-result))
        (when (stringp yeah-check--wait-result)
          (unless (string-match-p "verdict: green"
                                  yeah-check--wait-result)
            (yeah-check--wait-fail
             "the answer of the wait does not carry the output of the run"))
          (unless (string-match-p "exited with the code 7"
                                  yeah-check--wait-result)
            (yeah-check--wait-fail
             "the answer of the wait does not carry the exit code of the run")))
        (let* ((session (and turn (yeah-turn-session turn)))
               (records (and session (yeah-session-records session)))
               (ends (and records
                          (cl-remove-if-not
                           (lambda (record)
                             (equal (plist-get record :type) "tool-end"))
                           records)))
               (requests (and records
                              (cl-remove-if-not
                               (lambda (record)
                                 (equal (plist-get record :type)
                                        "tool-request"))
                               records)))
               (bash-calls
                (and requests
                     (cl-count "bash" requests
                               :key (lambda (record)
                                      (plist-get record :tool))
                               :test #'equal)))
               (wait-end
                (and ends
                     (cl-find "job-wait" ends
                              :key (lambda (record)
                                     (plist-get record :tool))
                              :test #'equal))))
          (unless (and wait-end (equal 7 (plist-get wait-end :exit_code)))
            (yeah-check--wait-fail
             "the journal holds no tool-end of job-wait with the exit code of the run"))
          (unless (= 1 bash-calls)
            (yeah-check--wait-fail
             "the model started %d commands, and the road of the verdict needs one"
             bash-calls)))
        (when yeah-check--failures
          (dolist (failure (nreverse yeah-check--failures))
            (princ (format "the road of the verdict failed: %s\n" failure)))
          (kill-emacs 1))
        (princ "the session waits for its run and learns its verdict\n")
        (kill-emacs 0))
    (ignore-errors (delete-directory root t))))

;;; check-a-session-waits-for-its-run-and-learns-its-verdict.el ends here.
