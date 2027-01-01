;;; test-yeah-turn-budget-checkpoint.el --- the work budget writes its state -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The live session of 2026-12-30 spent five of its fourteen turns
;; before the first edit and handed off from memory each time.  The
;; checkpoint writes the state of the run at 65% of its work budget: the
;; last message and the tail of the reasoning, in a file the kernel
;; owns, so a handoff can name a path instead of re-summarizing.  It
;; rides once per run and writes nothing below the share.
;;
;; Wave i323 adds the checkpoint of the OUTPUT budget: the same state
;; file, written at `yeah-turn-output-checkpoint-at' percent of the
;; whole budget, at the settle that crossed the percent -- strictly
;; before the refusal that the spent budget can hand the next ask.  The
;; full-run test below holds a fake model that spends 40, 30, 10, 11 and
;; 12 output tokens across its asks of a budget of 100: the checkpoint
;; rides at the settle of the second batch (70 tokens), the delivery
;; that follows names the path, and the refusal comes with the fourth.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defun yeah-budget-checkpoint--records (session type)
  "Return the records of TYPE the journal of SESSION holds, in order."
  (cl-loop
   for r in (plist-get session :records)
   when (equal (plist-get r :type) type)
   collect r))

(ert-deftest yeah-turn-budget-checkpoint-rides-once-at-the-share ()
  "The checkpoint is written once at the share, with a real file."
  (let* ((root (make-temp-file "yeah-checkpoint-" t))
         (session (yeah-session-open "checkpoint" root))
         (turn (yeah-turn--make :session session :id "t-checkpoint"
                                :max-output 100))
         (yeah-turn-output-delivery-reserve-fraction 0)
         (yeah-turn-output-delivery-reserve-floor 0)
         (path nil))
    (unwind-protect
        (progn
          (setf (yeah-turn-output-tokens turn) 70)
          (setq path (yeah-turn--maybe-budget-checkpoint turn))
          (should path)
          (should (file-exists-p path))
          (with-temp-buffer
            (insert-file-contents path)
            (should (string-match-p "Run: t-checkpoint" (buffer-string)))
            (should (string-match-p "Output: 70 of 100" (buffer-string))))
          (let ((records (yeah-budget-checkpoint--records
                          session "budget-checkpoint")))
            (should (= 1 (length records)))
            (should (equal path (plist-get (car records) :path)))
            (should (equal 70 (plist-get (car records) :output)))
            (should (equal 100 (plist-get (car records) :budget))))
          ;; The checkpoint rides once: a second call writes nothing.
          (should-not (yeah-turn--maybe-budget-checkpoint turn))
          (should (= 1 (length (yeah-budget-checkpoint--records
                                session "budget-checkpoint")))))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-budget-checkpoint-below-the-share-writes-nothing ()
  "Below the share the run writes no checkpoint."
  (let* ((root (make-temp-file "yeah-checkpoint-below-" t))
         (session (yeah-session-open "checkpoint-below" root))
         (turn (yeah-turn--make :session session :id "t-below"
                                :max-output 100))
         (yeah-turn-output-delivery-reserve-fraction 0)
         (yeah-turn-output-delivery-reserve-floor 0))
    (unwind-protect
        (progn
          (setf (yeah-turn-output-tokens turn) 60)
          (should-not (yeah-turn--maybe-budget-checkpoint turn))
          (should-not (yeah-budget-checkpoint--records
                       session "budget-checkpoint")))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-budget-checkpoint-zero-fraction-writes-nothing ()
  "A fraction of zero turns the checkpoint off."
  (let* ((root (make-temp-file "yeah-checkpoint-zero-" t))
         (session (yeah-session-open "checkpoint-zero" root))
         (turn (yeah-turn--make :session session :id "t-zero"
                                :max-output 100))
         (yeah-turn-budget-checkpoint-fraction 0)
         (yeah-turn-output-delivery-reserve-fraction 0)
         (yeah-turn-output-delivery-reserve-floor 0))
    (unwind-protect
        (progn
          (setf (yeah-turn-output-tokens turn) 90)
          (should-not (yeah-turn--maybe-budget-checkpoint turn)))
      (ignore-errors (delete-directory root t)))))

(defun yeah-budget-checkpoint--probe ()
  "Register the tool the fake model calls, and allow it."
  (yeah-tools-reset-for-test)
  (yeah-perm-rules-reset-for-test)
  (yeah-tools-register
   (list :name "probe" :description "probe"
         :input (list (list :name "step" :type 'string))
         :handler (lambda (step) (format "the output of the probe %s" step))))
  (yeah-perm-rules-add (yeah-perm-rule-make "probe" "*" 'allow))
  (yeah-perm-rules-add (yeah-perm-rule-make "finish" "*" 'allow)))

(defun yeah-budget-checkpoint--answer (counter callback)
  "Answer with a call of the tool and the usage of a request.
COUNTER is the cell that holds the number of the answers the model
gave.  The spend of the run crosses 65 percent of its budget of 100
output tokens at the settle of the second batch (70 tokens) and the
budget itself at the settle of the fifth: the checkpoint must ride
between the two, while the third batch still runs.  The answer comes in
a tick and not in the stack of the call of the tool."
  (setcdr counter (1+ (cdr counter)))
  (when (< (cdr counter) 10)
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
                              (yeah-budget-checkpoint--answer
                               counter callback))))))
             (when usage (list usage))))))

(ert-deftest yeah-turn-output-checkpoint-fires-before-the-handoff ()
  "The checkpoint of the output budget is written before the kernel handoff.
The run settles a batch that crosses
`yeah-turn-output-checkpoint-at' percent of its budget: the checkpoint
file is written, the record rides the journal, the delivery that
follows names the path, a later batch still runs, and at the spent
budget the kernel refreshes the file and settles the handoff itself
\(wave i338) -- the refusal of the spent budget never comes."
  (let* ((root (make-temp-file "yeah-output-checkpoint-" t))
         (session (yeah-session-open "output-checkpoint" root))
         (counter (cons 0 0))
         (yeah-turn-output-delivery-reserve-fraction 0)
         (yeah-turn-output-delivery-reserve-floor 0)
         (yeah-turn-budget-checkpoint-fraction 0)
         turn)
    (unwind-protect
        (progn
          (yeah-budget-checkpoint--probe)
          (setq turn (yeah-turn-run session "do the thing"
                                    (lambda (_prompt callback)
                                      (yeah-budget-checkpoint--answer
                                       counter callback))
                                    nil 60000 2 nil nil nil nil nil nil 2
                                    nil nil 100))
          (let ((deadline (+ (float-time) 20)))
            (while (and (not (yeah-turn-done turn))
                        (< (float-time) deadline))
              (accept-process-output nil 0.02)))
          (should (yeah-turn-done turn))
          (should (eq t (yeah-turn-output-checkpoint-given turn)))
          (let* ((records (plist-get session :records))
                 (checkpoints (yeah-budget-checkpoint--records
                               session "budget-checkpoint"))
                 (checkpoint (car checkpoints))
                 (percent (cl-remove-if-not
                           (lambda (record) (plist-get record :percent))
                           checkpoints))
                 (refresh (cadr percent))
                 (index (cl-position checkpoint records))
                 (handoff (cl-find-if
                           (lambda (record)
                             (equal "handoff" (plist-get record :type)))
                           records))
                 (handoff-index (cl-position handoff records :test #'equal))
                 (demand (cl-loop for r in records
                                  when (and (equal "nudge"
                                                   (plist-get r :type))
                                            (string-match-p
                                             (concat "budget of the "
                                                     "output tokens of "
                                                     "this run is spent")
                                             (format "%s"
                                                     (or (plist-get r :payload)
                                                         ""))))
                                  return r))
                 (path (plist-get checkpoint :path)))
            ;; Two percent writes: the 65-percent one and the kernel's
            ;; refresh at the spent budget -- the work-budget road is
            ;; off in this test.
            (should (= 2 (length percent)))
            (should path)
            (should (file-exists-p path))
            (should (eq 65 (plist-get checkpoint :percent)))
            (should (= 100 (plist-get checkpoint :budget)))
            (should-not (plist-get checkpoint :at_spent))
            (should (plist-get refresh :at_spent))
            (should (equal path (plist-get refresh :path)))
            ;; The checkpoint precedes the kernel handoff, and the
            ;; demand road never lands beside the kernel road.
            (should index)
            (should handoff-index)
            (should (< index handoff-index))
            (should-not demand)
            (should (eq 'handed-off (yeah-turn-state turn)))
            (should (string-match-p (regexp-quote path)
                                    (plist-get handoff :next_step)))
            ;; A batch settled after the checkpoint: the run kept
            ;; working, the checkpoint refused nothing.
            (should (cl-loop for r in records
                             for i from 0
                             thereis (and (> i index)
                                          (equal "tool-end"
                                                 (plist-get r :type))
                                          (eq t (plist-get r :ok)))))
            ;; The notice of the delivery names the path.
            (should (cl-loop for r in (yeah-budget-checkpoint--records
                                       session "nudge")
                             thereis (and (equal path (plist-get r :path))
                                          (string-match-p
                                           "checkpoint of the state of this run"
                                           (format "%s"
                                                   (plist-get r :payload))))))
            ;; The file holds the run it belongs to.
            (with-temp-buffer
              (insert-file-contents path)
              (should (string-match-p
                       (concat "Run: "
                               (regexp-quote (yeah-turn-id turn)))
                       (buffer-string)))
              (should (string-match-p "Checkpoint percent: 65"
                                      (buffer-string)))
              (should (string-match-p
                       "Checkpoint at the spent budget: yes"
                       (buffer-string))))))
      (ignore-errors (yeah-turn-cancel turn "the test is over"))
      (ignore-errors (delete-directory root t)))))

(provide 'test-yeah-turn-budget-checkpoint)
;;; test-yeah-turn-budget-checkpoint.el ends here
