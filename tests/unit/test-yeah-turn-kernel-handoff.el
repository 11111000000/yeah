;;; test-yeah-turn-kernel-handoff.el --- the kernel settles the handoff at the spent budget -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; Wave i338: at the spent output budget the kernel settles the handoff
;; itself from the checkpoint the settle at 65 percent wrote (wave
;; i323) -- the model is not asked for a handoff it can no longer
;; afford, the calls of the crossing batch are not executed, and the
;; next micro-run continues from the checkpoint the event names.  The
;; measured road this replaces: 36 responses whose calls died
;; budget-refused (171K output tokens), six handoffs broken on the size
;; limits at death, and a state written only after the refusal (the
;; journals of 2026-12-31).
;;
;; The control of the second test: without a checkpoint the demand road
;; stands -- the budget nudge appears.  A kernel road that fires beside
;; no checkpoint fails that by its own assertion.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-control)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defun yeah-kernel-handoff-test--records (session type)
  "Return the records of TYPE the journal of SESSION holds, in order."
  (cl-loop
   for r in (plist-get session :records)
   when (equal (plist-get r :type) type)
   collect r))

(defun yeah-kernel-handoff-test--wait (control)
  "Wait until the controller of the test is idle, or ten seconds pass."
  (let ((deadline (+ (float-time) 10)))
    (while (and (or (yeah-control-active-turn control)
                    (/= 0 (length (yeah-control-pending control))))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(ert-deftest yeah-turn-kernel-settles-the-handoff-at-the-spent-budget ()
  "The output budget dies with a checkpoint on disk: the kernel
settles the handoff itself, the crossing batch's calls are not
executed, and the continuation completes the run."
  (let* ((root (make-temp-file "yeah-kernel-handoff-" t))
         (session (yeah-session-open "kernel-handoff" root))
         (yeah-perm--rules (list (yeah-perm-rule-make "*" "*" 'allow)))
         (asks 0)
         (transport
          (lambda (_prompt callback)
            (setq asks (1+ asks))
            (cond
             ((= asks 1)
              (funcall callback
                       (list 'tool-call
                             (list (list :name "probe") (list) nil))
                       (list :yeah-usage
                             (list :input 500 :output 70
                                   :cache 0 :cached 0))))
             ((= asks 2)
              (funcall callback
                       (list 'tool-call
                             (list (list :name "probe") (list) nil))
                       (list :yeah-usage
                             (list :input 500 :output 45
                                   :cache 0 :cached 0))))
             (t
              (funcall callback
                       "The task is done.")))))
         (yeah-turn-default-max-output 100)
         (control (yeah-control-new session transport nil 60000 0))
         (first-id nil))
    (unwind-protect
        (progn
          (setq first-id (yeah-control-submit control "do the large task"))
          (yeah-kernel-handoff-test--wait control)
          (when-let* ((run (yeah-control-active-turn control)))
            (unless (yeah-turn-done run)
              (ignore-errors (yeah-turn-cancel run "the check is over"))))
          (let* ((records (yeah-kernel-handoff-test--records session "handoff"))
                 (turn-ends (yeah-kernel-handoff-test--records session "turn-end"))
                 (checkpoints (yeah-kernel-handoff-test--records session "budget-checkpoint"))
                 (nudges (yeah-kernel-handoff-test--records session "nudge"))
                 (ends (yeah-kernel-handoff-test--records session "tool-end")))
            ;; The kernel settled the handoff at the spent budget: the
            ;; event names the settlement, and the turn ended
            ;; handed-off.
            (should (= 1 (length records)))
            (should (string-match-p "kernel settled this handoff"
                                    (or (plist-get (car records) :summary) "")))
            (should (cl-find-if
                     (lambda (record)
                       (equal "handed-off" (plist-get record :state)))
                     turn-ends))
            ;; The checkpoint rode before the death (wave i323).
            (should checkpoints)
            ;; The calls of the crossing batch were not executed: one
            ;; probe tool-end only.
            (should (= 1 (length (cl-remove-if-not
                                  (lambda (record)
                                    (equal "probe" (plist-get record :tool)))
                                  ends))))
            ;; The demand road never landed beside the kernel road.
            (should (= 0 (length nudges)))))
      (yeah-tools-unregister "probe")
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-kernel-handoff-demand-road-without-checkpoint ()
  "The control: without a checkpoint the demand road stands -- the
budget nudge appears and the model is asked for the report.  A kernel
road that fires beside no checkpoint fails this by its own assertion."
  (let* ((root (make-temp-file "yeah-kernel-handoff-none-" t))
         (session (yeah-session-open "kernel-handoff-none" root))
         (yeah-perm--rules (list (yeah-perm-rule-make "*" "*" 'allow)))
         (asks 0)
         (yeah-turn-budget-checkpoint-fraction nil)
         (yeah-turn-output-checkpoint-at nil)
         (yeah-turn-default-max-output 100)
         (transport
          (lambda (_prompt callback)
            (setq asks (1+ asks))
            (cond
             ((= asks 1)
              (funcall callback
                       (list 'tool-call
                             (list (list :name "probe") (list) nil))
                       (list :yeah-usage
                             (list :input 500 :output 70
                                   :cache 0 :cached 0))))
             ((= asks 2)
              (funcall callback
                       (list 'tool-call
                             (list (list :name "probe") (list) nil))
                       (list :yeah-usage
                             (list :input 500 :output 45
                                   :cache 0 :cached 0)))))))
         (control (yeah-control-new session transport nil 60000 0)))
    (unwind-protect
        (progn
          (yeah-control-submit control "do the large task")
          (yeah-kernel-handoff-test--wait control)
          (when-let* ((run (yeah-control-active-turn control)))
            (unless (yeah-turn-done run)
              (ignore-errors (yeah-turn-cancel run "the check is over"))))
          (let ((nudges (yeah-kernel-handoff-test--records session "nudge")))
            (should (cl-find-if
                     (lambda (record)
                       (string-match-p "the budget of the output tokens"
                                       (or (plist-get record :payload) "")))
                     nudges))))
      (yeah-tools-unregister "probe")
      (ignore-errors (delete-directory root t)))))

;;; test-yeah-turn-kernel-handoff.el ends here
