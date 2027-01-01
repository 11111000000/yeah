;;; check-the-budget-warns-before-it-refuses.el --- the budget warns before it refuses -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The budget of the output tokens of wave i49 refuses the batch after
;; the budget is spent: the model reads the demand only after the work
;; it asked for was refused.  The live turn of 2026-12-10
;; (session-2-f0236e) met the refusal at 39,936 tokens of a budget of
;; 32,768 -- seven thousand tokens past the line, and the whole batch
;; was lost.
;;
;; Since wave i52 the budget warns before it refuses: when the settled
;; output crosses `yeah-turn-output-warning-fraction' of the budget,
;; the results of the batch that crossed it carry a warning, the
;; journal holds it as a nudge, and the model can wrap the work up
;; while the next batch still runs.
;;
;; Three things are checked here.
;;
;; 1. The batch that crosses the warning share still runs: the warning
;;    does not refuse anything.
;; 2. The model reads the warning: the result it receives carries the
;;    words that name the near end of the budget.
;; 3. The journal holds the warning, and the run ends through `finish'
;;    as a completed run.
;;
;; The model here is a FAKE: a transport that reports usage, calls the
;; tool twice and then finishes.  No network is touched.
;;
;; The delivery reserve is zeroed here: its floor of 4096 tokens would
;; put the work line of a budget of 100 under the warning share, and the
;; batch that the warning should name would be refused before the
;; warning ever rode (ELISP §11.40).
;;
;; Exit codes: 0 -- the warning rides and the run ends; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defconst yeah-check--budget 100
  "The budget of the output tokens of the run of the check.
The warning share of the kernel is 0.8 by default, so the warning
crosses at eighty tokens and the refusal at a hundred.")

(defconst yeah-check--tool-limit 20
  "How many calls the fake model makes before it stops.
The limit is the safety net of the check: a run that does not end by
itself must not hang the check.")

(defun yeah-check--probe ()
  "Register the tool the fake model calls, and allow it."
  (yeah-tools-reset-for-test)
  (yeah-perm-rules-reset-for-test)
  (yeah-tools-register
   (list :name "probe" :description "probe"
         :input (list (list :name "step" :type 'string))
         :handler (lambda (step) (format "the output of the probe %s" step))))
  (yeah-perm-rules-add (yeah-perm-rule-make "probe" "*" 'allow))
  (yeah-perm-rules-add (yeah-perm-rule-make "finish" "*" 'allow)))

(defun yeah-check--answer (counter seen callback)
  "Answer the model with usage, a call of the tool and then the finish.
COUNTER is the cell that counts the answers, and SEEN is the cell that
collects the results the model reads.  The first answer reports fifty
output tokens, the second forty more -- ninety of a hundred, past the
warning share and under the budget -- and the third finishes the run."
  (setcdr counter (1+ (cdr counter)))
  (let* ((round (cdr counter))
         (usage (when (<= round 2)
                  (list :yeah-usage
                        (list :input 100 :output (if (= round 1) 50 40))))))
    (cond
     ((= round 1)
      (apply #'funcall callback
             (list 'tool-call
                   (list (list :name "probe")
                         (list "step-1")
                         (lambda (value)
                           (push (cons 1 value) (cdr seen))
                           (run-at-time
                            0 nil
                            (lambda ()
                              (yeah-check--answer counter seen callback))))))
             (when usage (list usage))))
     ((= round 2)
      (apply #'funcall callback
             (list 'tool-call
                   (list (list :name "probe")
                         (list "step-2")
                         (lambda (value)
                           (push (cons 2 value) (cdr seen))
                           (run-at-time
                            0 nil
                            (lambda ()
                              (yeah-check--answer counter seen callback))))))
             (when usage (list usage))))
     ((= round 3)
     ;; The first wrap-up was only a `finish': the kernel correctly
     ;; refuses it and asks for the answer in the message.
      (funcall callback
               (list 'tool-call
                     (list (list :name "finish")
                           (list "the run is done")
                           (lambda (_value)
                             (run-at-time
                              0 nil
                              (lambda ()
                                (yeah-check--answer counter seen callback))))))))
     ((= round 4)
     ;; The model obeys the demand after the refusal settles: it writes
     ;; the answer as message text.  The kernel asks for `finish'.
      (funcall callback
               (list 'tool-call
                     (list (list :name "finish")
                           (list "the run is done")
                           (lambda (_value) nil)))
               (list :yeah-usage (list :input 100 :output 10)
                     :yeah-streamed-text "The run is done, and the check can verify it."))))))


(defun yeah-check--transport (counter seen)
  "Return a transport whose model works, reads and finishes.
COUNTER counts the answers; SEEN collects the results the model reads."
  (lambda (_prompt callback)
    (yeah-check--answer counter seen callback)))

(defun yeah-check--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(defun yeah-check--run ()
  "Run a turn whose model is warned and finishes, and return what happened."
  (let* ((root (make-temp-file "yeah-warn" t))
         (session (yeah-session-open "warn" root))
         (counter (cons 0 0))
         (seen (cons 0 nil))
         (yeah-turn-output-delivery-reserve-fraction 0)
         (yeah-turn-output-delivery-reserve-floor 0)
         (turn nil))
    (yeah-check--probe)
    (setq yeah-turn-default-max-wrap-ups 3)
    (setq turn
          (yeah-turn-run session "do the thing"
                           (yeah-check--transport counter seen)
                           nil 60000 2 nil nil nil nil nil nil nil nil
                           nil yeah-check--budget))
    (let ((deadline (+ (float-time) 20)))
      (while (and (not (yeah-turn-done turn))
                  (< (float-time) deadline))
        (accept-process-output nil 0.02)))
    (setq yeah-turn-default-max-wrap-ups 2)
    (let ((result (list :calls (cdr counter)
                        :seen (reverse (cdr seen))
                        :state (yeah-turn-state turn)
                        :done (yeah-turn-done turn)
                        :records (yeah-check--records root "warn"))))
      (unless (yeah-turn-done turn)
        (ignore-errors (yeah-turn-cancel turn "the check is over")))
      (ignore-errors (delete-directory root t t))
      result)))

(defun yeah-check--records-of-type (records type)
  "Return the records of TYPE in RECORDS."
  (cl-remove-if-not (lambda (record)
                      (equal type (plist-get record :type)))
                    records))

(defun yeah-check--tool-ends (records)
  "Return the records of the calls of the probe that ran in RECORDS.
The call of `finish' is a tool too, but it is the end of the run and not
the work the warning bounds."
  (cl-remove-if-not (lambda (record)
                      (and (equal "probe" (plist-get record :tool))
                           (not (eq (plist-get record :ok) :false))))
                    (yeah-check--records-of-type records "tool-end")))

(defun yeah-check--failures (result)
  "Return the ways in which the run was not warned before it was refused."
  (let* ((records (plist-get result :records))
         (tool-ends (yeah-check--tool-ends records))
         (warnings (cl-remove-if-not
                    (lambda (record)
                      (and (equal "nudge" (plist-get record :type))
                           (string-match-p "nearly spent"
                                           (format "%s" (or (plist-get record :payload) "")))))
                    (yeah-check--records-of-type records "nudge")))
         (seen (plist-get result :seen))
         (second (cdr (assoc 2 seen)))
         (failures nil))
    (unless (plist-get result :done)
      (push (format "the run did not end: the model answered %d times and the run went on"
                    (plist-get result :calls))
            failures))
    (unless (eq 'completed (plist-get result :state))
      (push (format "the run ended in %S, not completed: the warning did not let the model wrap up"
                    (plist-get result :state))
            failures))
    (unless (= 2 (length tool-ends))
      (push (format "the run made %d calls of the tools that ran: the batch past the warning share must run, not be refused"
                    (length tool-ends))
            failures))
    (unless warnings
      (push "the journal holds no warning of the near end of the budget"
            failures))
    (unless (and second (stringp second)
                 (string-match-p "nearly spent" second))
      (push "the model did not read the warning: the result of the second call does not carry it"
            failures))
    (when (and second (stringp second)
               (string-match-p "The call was refused" second))
      (push "the batch past the warning share was refused: the warning refused what it should only name"
            failures))
    failures))

(let ((failures (yeah-check--failures (yeah-check--run))))
  (dolist (failure failures)
    (message "budget-warning: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-budget-warns-before-it-refuses.el ends here
