;;; check-the-usage-of-one-response-is-written-once.el --- the shapes of one response write the usage once -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The defect: one request of the provider was billed three times.  The
;; journal of the live run of 1 December 2026 (the session `calc') holds
;; three records of the usage of one request with the same numbers: the
;; text of the model wrote them, the tool call of the same response wrote
;; them again, and the empty message that followed the batch of the tools
;; wrote them a third time.  The gate of the journal held only the road to
;; the answer -- the reasoning of the model, the result of a tool, the
;; sentinel of a stream -- and every other shape of the response wrote the
;; usage again.
;;
;; The response is one request, and the journal bills the request: the
;; shapes of one response carry the same numbers, and the run writes the
;; usage when numbers it has not written arrive.  A conversation that does
;; not grow is not a new request.
;;
;; This check runs the kernel itself, no service and no network, and
;; proves four things:
;;
;; 1. a response that carries a tool call, and the empty message that
;;    follows the batch of its tool, writes one record of the usage;
;; 2. the request that follows, whose numbers grew, writes its own record;
;; 3. the record holds the cache of the provider -- the tokens it served
;;    from the cache -- when the provider reported them, and a provider
;;    that reported none leaves the field out;
;; 4. the counters of the run bill the requests and not the shapes.
;;
;; The model here is a FAKE (the model is a FAKE): it plays the shape of
;; the live run.  No network is touched.
;;
;; Exit codes: 0 -- the usage of one response is written once; 1 -- it is
;; not.

;;; Code:

(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defun yeah-check--fail (ok message)
  "Return MESSAGE when OK is nil, and nil when OK holds."
  (unless ok
    message))

(defun yeah-check--usage-once-records-of-type (records type)
  "Return the records of TYPE in RECORDS."
  (cl-remove-if-not (lambda (record)
                      (equal type (plist-get record :type)))
                    records))

(defun yeah-check--usage-once-probe ()
  "Register the tool the fake model calls, and allow it."
  (yeah-tools-reset-for-test)
  (yeah-perm-rules-reset-for-test)
  (yeah-tools-register
   (list :name "probe" :description "probe" :input nil
         :handler (lambda () "tool output")))
  (yeah-perm-rules-add (yeah-perm-rule-make "probe" "*" 'allow)))

(defun yeah-check--usage-once-wait (turn)
  "Wait until TURN is done, or ten seconds pass."
  (let ((deadline (+ (float-time) 10)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(defun yeah-check--usage-once-provider ()
  "Return a transport that plays the shape of the live run of 1 December.
The first request answers with a call of a tool and reports its tokens; the
batch of the tool is followed by the empty message of the provider, which
carries the same info; the second request answers with `finish' and reports
tokens that grew.  The first request reports the tokens the provider served
from its cache; the second reports none."
  (let ((count 0)
        (first (list :yeah-usage (list :input 1200 :output 34 :cached 700)))
        (second (list :yeah-usage (list :input 1300 :output 40))))
    (lambda (_prompt callback)
      (setq count (1+ count))
      (if (= count 1)
          (funcall callback
                   (list 'tool-call
                         (list (list :name "probe") (list)
                               (lambda (_value)
                                 (funcall callback "" first))))
                   first)
        (funcall callback
                 (list 'tool-call
                       (list (list :name "finish")
                             (list "the work is done")
                             (lambda (_value) nil)))
                 second)))))

(let* ((root (make-temp-file "yeah-usage-shape" t))
       (session (yeah-session-open "usage-shape" root))
       (turn nil)
       (records nil)
       (usages nil)
       (failures nil))
  (unwind-protect
      (progn
        (yeah-check--usage-once-probe)
        (setq turn (yeah-turn-run session "start"
                                  (yeah-check--usage-once-provider)
                                  nil 60000 2))
        (yeah-check--usage-once-wait turn)
        (setq records (yeah-session-records session))
        (setq usages (yeah-check--usage-once-records-of-type records "usage"))
        ;; 1 and 2: two requests, two records, and the run is done.
        (unless (eq 'completed (yeah-turn-state turn))
          (push (format "the run ended in %S, not completed"
                        (yeah-turn-state turn))
                failures))
        (unless (= 2 (length usages))
          (push (format "the journal holds %d record(s) of the usage of two requests: one response was billed per shape"
                        (length usages))
                failures))
        ;; the numbers of the records are the numbers of the requests
        (unless (and (= 2 (length usages))
                     (equal 1200 (plist-get (nth 0 usages) :input))
                     (equal 34 (plist-get (nth 0 usages) :output))
                     (equal 1300 (plist-get (nth 1 usages) :input))
                     (equal 40 (plist-get (nth 1 usages) :output)))
          (push (format "the records hold other numbers than the provider reported: %S"
                        (mapcar (lambda (record)
                                  (list (plist-get record :input)
                                        (plist-get record :output)))
                                usages))
                failures))
        ;; 3: the cache of the provider, and its absence
        (unless (and (= 2 (length usages))
                     (equal 700 (plist-get (nth 0 usages) :cached))
                     (null (plist-get (nth 0 usages) :cache))
                     (null (plist-get (nth 1 usages) :cached)))
          (push (format "the record does not hold the cache of the provider as the provider reported it: %S"
                        (mapcar (lambda (record)
                                  (list (plist-get record :cache)
                                        (plist-get record :cached)))
                                usages))
                failures))
        ;; 4: the counters of the run bill the requests, not the shapes
        (unless (and (= 2500 (yeah-turn-input-tokens turn))
                     (= 74 (yeah-turn-output-tokens turn)))
          (push (format "the run counted %s input and %s output tokens, not the 2500 and 74 of its two requests"
                        (yeah-turn-input-tokens turn)
                        (yeah-turn-output-tokens turn))
                failures)))
    (ignore-errors (delete-directory root t t)))
  (dolist (failure (nreverse failures))
    (message "usage-shape: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-usage-of-one-response-is-written-once.el ends here
