;;; check-the-usage-update-carries-the-load-of-the-window.el --- canary for the wire -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The report on the window of the context (docs/CONTEXT-WINDOW-REPORT.ru.md,
;; sections 1 and 4) named the bar of the context the one number that made
;; the comparison with another harness possible -- and the bar was fed the
;; estimate of the whole journal, so a run that held a long journal showed
;; hundreds of percent of its budget while the provider saw a window a few
;; percent full.  The wave 153 made the measure of the context the window
;; the model reads; this check holds the wire to the same measure.
;;
;; The check plays a session whose journal holds four hundred results of
;; tools -- a journal long enough that its folded estimate crosses the
;; budget of the kernel -- with one report of the provider at its end, and
;; asserts:
;;
;; 1. the usage update the client sees carries `used' equal to the measure
;;    of the context -- the bounded window floored by the report of the
;;    provider -- and under the budget, and `size' equal to the budget of
;;    the kernel and to nothing else;
;; 2. the update reaches only the client that asked for the outcome of a
;;    run: a client that announced nothing is served no update at all.
;;
;; The verdict is decided by construction: the control of the claim puts
;; the sum of the tokens of the run into `used' -- the folded estimate of
;; the whole journal plus the reports of the provider -- and the check then
;; fails by its own assertion, because that sum crosses the budget the
;; window never crossed.
;;
;; Exit codes: 0 -- the update carries the load of the window; 1 -- it does
;; not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-session)
(require 'yeah-context)
(require 'yeah-acp-vocabulary)
(require 'yeah-acp)

(defconst yeah-check--records 400
  "How many results of tools the journal of the run holds.")

(defconst yeah-check--reported 3100
  "What the provider reported for the last request of the run.")

(defun yeah-check--session ()
  "Return a session whose journal is long and whose window is small."
  (let* ((root (make-temp-file "yeah-usage-update" t))
         (session (yeah-session-open "usage" root)))
    (dotimes (_ yeah-check--records)
      (yeah-events-write session "tool-end" :tool "read" :ok t
                         :payload (make-string 600 ?x)))
    (yeah-events-write session "usage"
                       :input (- yeah-check--reported 100) :output 100)
    session))

(defun yeah-check--update-of (session key announced)
  "Send the usage update of SESSION to a client of KEY.
ANNOUNCED says whether the client asked for the outcome of a run.
Return the lines the client read."
  (puthash key (when announced
                 (list :_meta (list yeah-acp-outcome-capability t)))
           yeah-acp--client-capabilities)
  (let ((lines nil))
    (yeah-acp--send-usage
     (list :id "check-session" :session session :connection key
           :output (lambda (line) (push line lines)))
     session)
    (nreverse lines)))

(let* ((session (yeah-check--session))
       (records (yeah-context-project session))
       (usage (yeah-context-usage records))
       (measure (yeah-context-size records))
       (lines (yeah-check--update-of session "check-outcome-asked" t))
       (failures nil))
  ;; 1. The update carries the load of the window and the budget of the kernel.
  (if (null lines)
      (push "the client that asked for the outcome of a run got no usage update"
            failures)
    (let* ((message (json-parse-string (car lines) :object-type 'plist))
           (update (plist-get (plist-get message :params) :update))
           (used (plist-get update :used))
           (size (plist-get update :size)))
      (unless (equal "usage_update" (plist-get update :sessionUpdate))
        (push (format "the update is %S and not a usage update"
                      (plist-get update :sessionUpdate))
              failures))
      (unless (and (numberp used) (= used measure))
        (push (format "the update says used=%S and the measure of the context is %S: the wire carries a number the kernel does not measure"
                      used measure)
              failures))
      (unless (< used yeah-context-default-budget)
        (push (format "the update says used=%S and crosses the budget of %d: the bar shows the journal and not the window"
                      used yeah-context-default-budget)
              failures))
      (unless (>= used yeah-check--reported)
        (push (format "the update says used=%S and sits under the report of the provider %d: the floor of the measure is gone from the wire"
                      used yeah-check--reported)
              failures))
      (unless (and (numberp size) (= size yeah-context-default-budget))
        (push (format "the update says size=%S and not the budget of the kernel %d: the kernel named a window it does not know"
                      size yeah-context-default-budget)
              failures))))
  ;; 2. A client that asked for nothing is served nothing.
  (let ((quiet (yeah-check--update-of session "check-outcome-quiet" nil)))
    (when quiet
      (push (format "a client that asked for no outcome got %d update(s): the unstable update travelled to a client that did not ask for it"
                    (length quiet))
            failures)))
  ;; The shape of the session is what the report speaks of: say it once.
  (unless (> (plist-get usage :estimated) yeah-context-default-budget)
    (push (format "the journal of %d records estimates at %d tokens and does not cross the budget of %d: the shape of the run of the report is not here"
                  (length records) (plist-get usage :estimated)
                  yeah-context-default-budget)
          failures))
  (dolist (failure failures)
    (message "check-the-usage-update-carries-the-load-of-the-window: %s" failure))
  (when failures
    (message "check-the-usage-update-carries-the-load-of-the-window: FAILED")
    (kill-emacs 1))
  (message "check-the-usage-update-carries-the-load-of-the-window: the journal of %d records estimates at %d tokens, the measure of the window is %d, the update carries used=%d size=%d to the client that asked and nothing to the client that did not"
           (length records) (plist-get usage :estimated) measure measure
           yeah-context-default-budget)
  (message "check-the-usage-update-carries-the-load-of-the-window: passed")
  (kill-emacs 0))

;;; check-the-usage-update-carries-the-load-of-the-window.el ends here
