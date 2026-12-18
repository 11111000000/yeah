;;; check-a-session-that-spends-its-ceiling-ends-the-run.el --- the ceiling of the session ends the run -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; A session that keeps running pays without an end.  The kernel gives
;; the session a ceiling of tokens (wave i154): the sum travels over
;; every `usage' record of the session -- the runs before this one paid
;; too -- and when the ceiling is spent the run refuses the next batch
;; of work and asks for the report, the same way the budgets of the
;; calls and of the output tokens do.
;;
;; Four things are checked here.
;;
;; 1. The calls under the ceiling run: the first two calls of the tool
;;    ran, because the session had not crossed its ceiling yet.
;; 2. The call after the ceiling is spent is refused: the tool does not
;;    run again.
;; 3. The run asks for its report: the journal holds the demand, and
;;    the demand names the ceiling of the session tokens.
;; 4. A model that never reports ends the run, and the journal says
;;    that the ceiling of the session tokens was the reason.
;;
;; The model here is a FAKE: a transport that reports usage and calls a
;; tool again and again, and never calls the tool that ends the run.
;; No network is touched and no tool runs past the ceiling.
;;
;; Control: the predicate of the ceiling stops reading the sum --
;;   sed -i 's/(>= (yeah-turn--session-reported-tokens turn) ceiling)/(>= ceiling 0)/' lib/yeah-turn.el
;; -- and the check answers red: the tool runs past the ceiling and the
;; demand never rides the journal.
;;
;; Exit codes: 0 -- the run asked for its report and ended; 1 -- it did
;; not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defconst yeah-check--ceiling 3500
  "The ceiling of the tokens of the session of the check.
The ceiling is small so that the check is fast; the number is a
parameter of the kernel and not a constant of the check.")

(defconst yeah-check--tool-limit 40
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

(defun yeah-check--answer (counter callback)
  "Answer the model with the usage of a request and another call of the tool.
COUNTER is the cell that holds the number of the answers the model
gave.  Every answer reports one thousand input tokens, so that the
sum of the session crosses the ceiling between the third and the
fourth answer.  The answer comes in a tick and not in the stack of
the call of the tool: the answers of the model inside the answers of
the model nest deeper than the Lisp interpreter allows."
  (setcdr counter (1+ (cdr counter)))
  (when (< (cdr counter) yeah-check--tool-limit)
    (apply #'funcall callback
           (list 'tool-call
                 ;; Every call of the tool carries its own argument: the
                 ;; harness runs the same call once, and a fake model
                 ;; that repeats one call asks for a drop and not for
                 ;; work.
                 (list (list :name "probe")
                       (list (format "step-%d" (cdr counter)))
                       (lambda (_value)
                         (run-at-time
                          0 nil
                          (lambda ()
                            (yeah-check--answer counter callback))))))
           ;; The usage of every request carries numbers the run has
           ;; not written yet: a request whose numbers repeat the last
           ;; settled request is a shape of one response, and the
           ;; journal bills the request, not the shape of it.
           (list (list :yeah-usage
                       (list :input (* 1000 (cdr counter)) :output 0))))))

(defun yeah-check--transport (counter)
  "Return a transport whose model reports usage and calls the tool again.
COUNTER is the cell that holds the number of the answers the model gave.
The model never calls the tool that ends the run: the run must ask for
the report and must end without one."
  (lambda (_prompt callback)
    (yeah-check--answer counter callback)))

(defun yeah-check--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(defun yeah-check--run ()
  "Run a turn whose session crosses its ceiling, and return what happened."
  (let* ((root (make-temp-file "yeah-ceiling" t))
         (session (yeah-session-open "ceiling" root))
         (counter (cons 0 0))
         (turn nil))
    (yeah-check--probe)
    (let ((yeah-turn-default-max-session-tokens yeah-check--ceiling))
      (setq turn (yeah-turn-run session "do the thing"
                                 (yeah-check--transport counter)
                                 nil 60000 2 nil nil nil nil nil nil nil nil
                                 nil 0))
      (let ((deadline (+ (float-time) 20)))
        (while (and (not (yeah-turn-done turn))
                    (< (float-time) deadline))
          (accept-process-output nil 0.02)))
      (let ((result (list :calls (cdr counter)
                          :state (yeah-turn-state turn)
                          :done (yeah-turn-done turn)
                          :error (yeah-turn-error turn)
                          :records (yeah-check--records root "ceiling"))))
        (unless (yeah-turn-done turn)
          (ignore-errors (yeah-turn-cancel turn "the check is over")))
        (ignore-errors (delete-directory root t t))
        result))))

(defun yeah-check--records-of-type (records type)
  "Return the records of TYPE in RECORDS."
  (cl-remove-if-not (lambda (record)
                      (equal type (plist-get record :type)))
                    records))

(defun yeah-check--tool-ends (records)
  "Return the records of the calls of the tools that ran in RECORDS."
  (cl-remove-if-not (lambda (record)
                      (not (eq (plist-get record :ok) :false)))
                    (yeah-check--records-of-type records "tool-end")))

(defun yeah-check--session-spent (records)
  "Return the tokens the settled requests of RECORDS reported."
  (let ((total 0))
    (dolist (record (yeah-check--records-of-type records "usage") total)
      (setq total (+ total
                     (or (plist-get record :input) 0)
                     (or (plist-get record :output) 0))))))

(defun yeah-check--failures (result)
  "Return the ways in which the run did not end on the ceiling."
  (let* ((records (plist-get result :records))
         (tool-ends (yeah-check--tool-ends records))
         (demands (cl-remove-if-not
                   (lambda (record)
                     (and (equal "nudge" (plist-get record :type))
                          (string-match-p "ceiling of the session tokens"
                                          (format "%s" (or (plist-get record :payload) "")))))
                   (yeah-check--records-of-type records "nudge")))
         (unfinished (yeah-check--records-of-type records "unfinished"))
         (spent (yeah-check--session-spent records))
         (failures nil))
    (unless (plist-get result :done)
      (push (format "the run did not end: the model called the tool %d times and the run went on"
                    (plist-get result :calls))
            failures))
    (unless (eq 'failed (plist-get result :state))
      (push (format "the run ended in %S, not failed: the ceiling of the session tokens did not stop it"
                    (plist-get result :state))
            failures))
    (unless (= 2 (length tool-ends))
      (push (format "the run made %d calls of the tools that ran: the first two calls under the ceiling must run, and the call after the ceiling must be refused"
                    (length tool-ends))
            failures))
    (unless (>= spent yeah-check--ceiling)
      (push (format "the session paid %d tokens and the ceiling was %d: the check did not cross the ceiling"
                    spent yeah-check--ceiling)
            failures))
    (unless demands
      (push "the run never asked for its report: the journal holds no demand that names the ceiling"
            failures))
    (unless unfinished
      (push "the journal holds no record of the end of the run"
            failures))
    (unless (and unfinished
                 (string-match-p "ceiling of the session tokens"
                                 (format "%s" (or (plist-get (car unfinished) :payload) ""))))
      (push "the journal does not say that the ceiling of the session tokens was the reason of the end"
            failures))
    failures))

(let ((failures (yeah-check--failures (yeah-check--run))))
  (dolist (failure failures)
    (message "session ceiling: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-session-that-spends-its-ceiling-ends-the-run.el ends here
