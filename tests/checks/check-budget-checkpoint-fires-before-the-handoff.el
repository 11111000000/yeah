;;; check-budget-checkpoint-fires-before-the-handoff.el --- the checkpoint of the output budget fires before the kernel handoff -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A run that dies on its output budget must leave its state on disk
;; before it dies.  The live self-development sessions died thirteen
;; times on the budget of the output tokens (the run of 2026-12-30
;; alone died mid-task twice), and every death wrote the handoff state
;; only AFTER the refusal: the next run inherited a summary the dying
;; run made from memory while its budget was already gone.
;;
;; Wave i323 makes the kernel write the checkpoint of the run at
;; `yeah-turn-output-checkpoint-at' percent of its full output budget,
;; at the settle that crossed the percent -- strictly before the
;; refusal that the spent budget can hand the next ask.  The delivery
;; that follows names the path of the file, so the model can pass it
;; as the state of a `handoff' instead of re-summarizing.
;;
;; Wave i338 closes the road after the checkpoint: at the spent budget
;; the kernel refreshes the checkpoint file with the last words of the
;; run and settles the handoff itself -- the model is never asked for a
;; handoff it can no longer afford.  This check now reads the whole
;; road: the checkpoint at 65 percent, a batch that still runs, the
;; refresh at the spent budget, and the kernel handoff that names the
;; file.
;;
;; The run here settles five batches over a budget of 100 output
;; tokens: 40, 30, 10, 11 and 12.  The settle of the second batch
;; (70 tokens) crosses the 65 percent, the delivery that follows names
;; the file, the third batch still runs, and the refusal of the spent
;; budget comes with the fifth.
;;
;; Six things are checked here.
;;
;; 1. The run writes exactly two checkpoints of the output budget: the
;;    65-percent one and the kernel's refresh at the spent budget --
;;    the same file, and the refresh record carries `:at_spent'.
;; 2. The checkpoint is a real file that names the run and the
;;    spent-budget refresh.
;; 3. The delivery that follows the checkpoint names the path.
;; 4. The checkpoint precedes the kernel handoff, and the handoff's
;;    next step names the file.
;; 5. A batch settled after the checkpoint: the checkpoint refused
;;    nothing, the run kept working.
;; 6. The run ends `handed-off', and the demand road of the spent
;;    budget never lands beside the kernel road.
;;
;; The model here is a FAKE: a transport that reports usage and calls a
;; tool again and again, and never calls the tool that ends the run.
;; No network is touched and no tool runs past the budget.
;;
;; CONTROL (run by hand, never in CI):
;;
;;   cp lib/yeah-turn.el /tmp/yeah-turn.el.i323-backup
;;   sed -i '/maybe-output-checkpoint turn/d' lib/yeah-turn.el
;;   ./scripts/dev check tests/checks/check-budget-checkpoint-fires-before-the-refusal.el
;;   cp /tmp/yeah-turn.el.i323-backup lib/yeah-turn.el
;;   cmp lib/yeah-turn.el /tmp/yeah-turn.el.i323-backup
;;
;; Without the settle-road call the checkpoint never fires and the
;; check is red; with it back the check is green and the file is
;; byte-identical.  Never `git checkout --' a file that holds
;; uncommitted work.
;;
;; Exit codes: 0 -- the checkpoint rode before the refusal; 1 -- it
;; did not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defconst yeah-check--budget 100
  "The budget of the output tokens of the run of the check.
The budget is small so that the check is fast; the number is a parameter
of the kernel and not a constant of the check.")

(defconst yeah-check--tool-limit 10
  "How many answers the fake model gives before it stops.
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
  "Answer with a call of the tool and the usage of a request.
COUNTER is the cell that holds the number of the answers the model
gave.  The spend of the run crosses 65 percent of its budget of 100
output tokens at the settle of the second batch (70 tokens) and the
budget itself at the settle of the fifth: the checkpoint must ride
between the two, while the third batch still runs.  The answer comes in
a tick and not in the stack of the call of the tool."
  (setcdr counter (1+ (cdr counter)))
  (when (< (cdr counter) yeah-check--tool-limit)
    (let* ((round (cdr counter))
           (usage (when (<= round 5)
                    (list :yeah-usage
                          (list :input 100
                                :output (nth (1- round)
                                             '(40 30 10 11 12)))))))
      (apply #'funcall callback
             (list 'tool-call
                   ;; Every call carries its own argument: the harness
                   ;; runs the same call once.
                   (list (list :name "probe")
                         (list (format "step-%d" round))
                         (lambda (_value)
                           (run-at-time
                            0 nil
                            (lambda ()
                              (yeah-check--answer counter callback))))))
             (when usage (list usage))))))

(defun yeah-check--transport (counter)
  "Return a transport whose model reports usage and calls the tool again.
COUNTER is the cell that holds the number of the answers the model gave.
The model never calls the tool that ends the run: the run must end on
its spent budget, and the checkpoint must have ridden before it."
  (lambda (_prompt callback)
    (yeah-check--answer counter callback)))

(defun yeah-check--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(defun yeah-check--records-of-type (records type)
  "Return the records of TYPE in RECORDS."
  (cl-remove-if-not (lambda (record)
                      (equal type (plist-get record :type)))
                    records))

(defun yeah-check--usage-output (records)
  "Return the output tokens the settled requests of RECORDS reported."
  (let ((total 0))
    (dolist (record (yeah-check--records-of-type records "usage") total)
      (setq total (+ total (or (plist-get record :output) 0))))))

(defun yeah-check--run ()
  "Run a turn whose spend crosses the checkpoint percent, then the budget."
  (let* ((root (make-temp-file "yeah-output-checkpoint-" t))
         (session (yeah-session-open "output-checkpoint" root))
         (counter (cons 0 0))
         (yeah-turn-output-delivery-reserve-fraction 0)
         (yeah-turn-output-delivery-reserve-floor 0)
         (yeah-turn-budget-checkpoint-fraction 0)
         (turn nil))
    (unwind-protect
        (progn
          (yeah-check--probe)
          (setq turn (yeah-turn-run session "do the thing"
                                    (yeah-check--transport counter)
                                    nil 60000 2 nil nil nil nil nil nil 2
                                    nil nil yeah-check--budget))
          (let ((deadline (+ (float-time) 20)))
            (while (and (not (yeah-turn-done turn))
                        (< (float-time) deadline))
              (accept-process-output nil 0.02)))
          (list :calls (cdr counter)
                :state (yeah-turn-state turn)
                :done (yeah-turn-done turn)
                :given (yeah-turn-output-checkpoint-given turn)
                :id (yeah-turn-id turn)
                :records (yeah-check--records root "output-checkpoint")))
      (ignore-errors (yeah-turn-cancel turn "the check is over"))
      (ignore-errors (delete-directory root t t)))))

(defun yeah-check--failures (result)
  "Return the ways in which RESULT does not show the checkpoint riding first."
  (let* ((records (plist-get result :records))
         (checkpoints (yeah-check--records-of-type records "budget-checkpoint"))
         (percent (cl-remove-if-not
                   (lambda (record) (plist-get record :percent))
                   checkpoints))
         (checkpoint (car percent))
         (refresh (cadr percent))
         (index (and checkpoint (cl-position checkpoint records :test #'equal)))
         (handoff (cl-find-if
                   (lambda (record) (equal "handoff" (plist-get record :type)))
                   records))
         (handoff-index (and handoff (cl-position handoff records :test #'equal)))
         (path (and checkpoint (plist-get checkpoint :path)))
         (demand (cl-loop for r in records
                          when (and (equal "nudge" (plist-get r :type))
                                    (string-match-p
                                     (concat "budget of the "
                                             "output tokens of "
                                             "this run is spent")
                                     (format "%s" (or (plist-get r :payload)
                                                      ""))))
                          return r))
         (spent (yeah-check--usage-output records))
         (failures nil))
    (unless (plist-get result :done)
      (push (format "the run did not end: the model answered %d times and the run went on"
                    (plist-get result :calls))
            failures))
    ;; The kernel settles the handoff at the spent budget (wave i338):
    ;; the run ends handed-off, and the demand road never lands.
    (unless (eq 'handed-off (plist-get result :state))
      (push (format "the run ended in %S, not handed-off: the kernel did not settle the handoff"
                    (plist-get result :state))
            failures))
    (when demand
      (push "the demand road of the spent budget landed beside the kernel road"
            failures))
    (unless (eq t (plist-get result :given))
      (push "the kernel never marked the checkpoint of the output budget as given"
            failures))
    (unless (= 2 (length percent))
      (push (format "the journal holds %d records of the checkpoint of the output budget, not 2"
                    (length percent))
            failures))
    (when checkpoint
      (unless path
        (push "the record of the checkpoint holds no path" failures))
      (unless (and path (file-exists-p path))
        (push (format "the checkpoint is not a file on disk: %S" path) failures))
      (unless (eq 65 (plist-get checkpoint :percent))
        (push (format "the checkpoint rode at %S percent, not 65"
                      (plist-get checkpoint :percent))
              failures))
      (unless (= yeah-check--budget (plist-get checkpoint :budget))
        (push (format "the record of the checkpoint names the budget %S, not %d"
                      (plist-get checkpoint :budget) yeah-check--budget)
              failures))
      (when (plist-get checkpoint :at_spent)
        (push "the 65-percent checkpoint is marked as the spent-budget write"
              failures)))
    (when refresh
      (unless (plist-get refresh :at_spent)
        (push "the second checkpoint carries no at_spent mark: the kernel did not refresh the file"
              failures))
      (unless (equal path (plist-get refresh :path))
        (push "the kernel refreshed a different file than the checkpoint named"
              failures)))
    (unless index
      (push "the checkpoint is not a record of the journal" failures))
    (unless handoff-index
      (push "the journal holds no handoff record" failures))
    (when (and index handoff-index)
      (unless (< index handoff-index)
        (push (format "the kernel handoff (record %d) precedes the checkpoint (record %d)"
                      handoff-index index)
              failures)))
    (when index
      (unless (cl-loop for r in records
                       for i from 0
                       thereis (and (> i index)
                                    (equal "tool-end" (plist-get r :type))
                                    (eq t (plist-get r :ok))))
        (push "no call of a tool ran after the checkpoint: the checkpoint refused the work"
              failures)))
    (when path
      (unless (cl-loop for r in (yeah-check--records-of-type records "nudge")
                       thereis (and (equal path (plist-get r :path))
                                    (string-match-p
                                     "checkpoint of the state of this run"
                                     (format "%s" (plist-get r :payload)))))
        (push "no delivery named the path of the checkpoint to the model"
              failures))
      (with-temp-buffer
        (insert-file-contents path)
        (unless (string-match-p
                 (concat "Run: " (regexp-quote (plist-get result :id)))
                 (buffer-string))
          (push "the file of the checkpoint does not name the run" failures))
        (unless (string-match-p "Checkpoint percent: 65" (buffer-string))
          (push "the file of the checkpoint does not name its percent" failures))
        (unless (string-match-p "Checkpoint at the spent budget: yes"
                                (buffer-string))
          (push "the refreshed file does not name the spent-budget write"
                failures))))
    (when (and handoff path)
      (unless (string-match-p (regexp-quote path)
                              (format "%s" (or (plist-get handoff :next_step)
                                               "")))
        (push "the handoff does not name the checkpoint file in its next step"
              failures)))
    (unless (>= spent yeah-check--budget)
      (push (format "the settled output of the run was %d tokens and the budget was %d: the run never crossed the budget"
                    spent yeah-check--budget)
            failures))
    failures))

(let ((failures (yeah-check--failures (yeah-check--run))))
  (dolist (failure failures)
    (message "output checkpoint: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-budget-checkpoint-fires-before-the-handoff.el ends here
