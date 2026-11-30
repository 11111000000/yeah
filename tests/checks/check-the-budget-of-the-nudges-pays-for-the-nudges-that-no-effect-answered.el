;;; check-the-budget-of-the-nudges-pays-for-the-nudges-that-no-effect-answered.el --- the budget of the nudges -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The budget of the nudges pays for the nudges that no effect answered: a
;; model that describes its next step again and again is a model that does
;; not work, and the run that keeps it alive pays for the nudges that
;; nobody answered.
;;
;; The budget also paid for the nudges that the model answered with a call
;; of a tool.  The model opened a run by describing the work it was going
;; to do, the run paid for the nudge, the model called a tool, and the run
;; kept the payment.  The live run of 2026-11-30 spent two of its three
;; nudges in the first fifteen seconds that way, and the run that was left
;; with one nudge had no supervision for the thirty minutes that followed.
;;
;; The payment is given back when the model acts after the nudge.  A run
;; whose model plans, acts, plans, acts and finishes is a run that works,
;; and the budget of the nudges does not touch it.
;;
;; Two things are checked here.
;;
;; 1. The run of the model that plans and acts reaches the `finish' of the
;;    work: the budget of one nudge is not spent by the two plans, because
;;    the model answered both of them with a call of a tool.
;; 2. The run of the model that only talks still ends as a run that did not
;;    finish: the budget pays for the nudges that no effect answered, and a
;;    model that never acts is a model that never answered.
;;
;; The control of the claim takes the payment back away: the nudges are paid
;; for and not given back, and the check then fails by its own assertion --
;; the run of the model that acts ends as a run that did not finish.
;;
;; The model here is a FAKE: a transport that plays the shape of a run.  No
;; network is touched and no model is called.
;;
;; Exit codes: 0 -- the budget pays for the nudges that no effect answered;
;; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defun yeah-check--probe ()
  "Register the tool the fake model calls, and allow it."
  (yeah-tools-reset-for-test)
  (yeah-perm-rules-reset-for-test)
  (yeah-tools-register
   (list :name "probe" :description "probe" :input nil
         :handler (lambda () "the probe ran")))
  (yeah-perm-rules-add (yeah-perm-rule-make "probe" "*" 'allow)))

(defun yeah-check--acts ()
  "Return a transport whose model plans, acts, plans, acts and finishes.
The model describes the work twice, and it calls a tool after each of the
descriptions: the plan is answered by the effect that follows it."
  (let ((count 0))
    (lambda (_prompt callback)
      (setq count (1+ count))
      (pcase count
        (1 (funcall callback "I'll start with the file."))
        (2 (funcall callback
                    (list 'tool-call
                          (list (list :name "probe") (list)
                                (lambda (_value)
                                  (funcall callback "Now the second part."))))))
        (3 (funcall callback
                    (list 'tool-call
                          (list (list :name "probe") (list)
                                (lambda (_value)
                                  (funcall callback
                                           (list 'tool-call
                                                 (list (list :name "finish")
                                                       (list "the work is done")
                                                       (lambda (_answer) nil)))))))))
        (_ (funcall callback "the work is done"))))))

(defun yeah-check--talks-only ()
  "Return a transport whose model only describes its next step."
  (lambda (_prompt callback)
    (funcall callback "I will write the file now.")))

(defun yeah-check--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(defun yeah-check--run (transport name)
  "Run a turn with TRANSPORT in the session NAME and return its records.
The budget of the nudges of the run is one, so that the run of a model that
acts twice has no budget left only if the plan is paid for."
  (let* ((root (make-temp-file "yeah-nudge-budget" t))
         (session (yeah-session-open name root)))
    (yeah-check--probe)
    (let ((turn (yeah-turn-run session "start" transport nil 60000 1)))
      (let ((deadline (+ (float-time) 5)))
        (while (and (not (yeah-turn-done turn))
                    (< (float-time) deadline))
          (accept-process-output nil 0.02))))
    (let ((records (yeah-check--records root name)))
      (ignore-errors (delete-directory root t t))
      records)))

(let* ((records (yeah-check--run (yeah-check--acts) "acts"))
       (talks (yeah-check--run (yeah-check--talks-only) "talks"))
       (finished (cl-some (lambda (record)
                            (and (equal "tool-end" (plist-get record :type))
                                 (equal "finish" (plist-get record :tool))))
                          records))
       (unfinished (cl-some (lambda (record)
                               (equal "unfinished" (plist-get record :type)))
                             records))
       (talks-unfinished (cl-some (lambda (record)
                                     (equal "unfinished" (plist-get record :type)))
                                   talks)))
  ;; 1. the run of the model that acts reaches the finish of the work.
  (unless finished
    (message "the run of the model that acts did not reach the finish: the log holds %d records"
             (length records))
    (kill-emacs 1))
  ;; 2. the run of the model that acts did not end as a run that did not finish.
  (when unfinished
    (message "the run of the model that acts ended as a run that did not finish: the budget of the nudges was spent by the plans it acted on")
    (kill-emacs 1))
  ;; 3. the run of the model that only talks still ends as a run that did not finish.
  (unless talks-unfinished
    (message "the run of the model that only talks did not end as a run that did not finish: the budget of the nudges pays for nothing")
    (kill-emacs 1))
  (kill-emacs 0))

;;; check-the-budget-of-the-nudges-pays-for-the-nudges-that-no-effect-answered.el ends here
