;;; test-yeah-turn-kernel-handoff.el --- the kernel settles the handoff at the spent budget -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; Wave i338: at the spent output budget the kernel settles the handoff
;; itself from the checkpoint file -- it refreshes the file with the
;; last words of the run and hands off from it, and the calls of the
;; crossing batch are not executed.  The model is never asked for a
;; handoff it can no longer afford (the journals of 2026-12-31: 36
;; responses whose calls died budget-refused carried 171K output
;; tokens, six handoffs broke on the size limits at death, and the
;; state was written only after the refusal).
;;
;; The geometry is the production one, not a degenerate small budget:
;; the budget is 32768 explicitly, the delivery reserve keeps its share
;; (0.2, floor 4096 -> 6554), so the work line is 26214 and the
;; checkpoint rides at 21299 (65 percent).  A small budget without the
;; reserve zeroed is spent before the first call -- the trap this
;; session's first draft died in (ELISP §11.40).
;;
;; Every scripted response stays under the bound of one response
;; (16384 tokens): a response that reaches the bound is treated as cut
;; by the provider and its calls are refused before the budget guard
;; ever reads them.
;;
;; The control (T3): with `yeah-turn-output-checkpoint-at' at zero the
;; kernel road is off and the demand road stands -- the budget nudge
;; appears and no handoff is settled.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-control)
(require 'yeah-handoff)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defvar yeah-kernel-handoff-test--probe-runs 0
  "How many times the probe tool of the fixture actually ran.")

(defun yeah-kernel-handoff-test--records (session type)
  "Return the records of TYPE the journal of SESSION holds, in order."
  (cl-loop
   for r in (plist-get session :records)
   when (equal (plist-get r :type) type)
   collect r))

(defun yeah-kernel-handoff-test--of-tool (records tool ok)
  "Return the tool-end RECORDS of TOOL whose :ok equals OK."
  (cl-remove-if-not
   (lambda (record)
     (and (equal tool (plist-get record :tool))
          (eq ok (plist-get record :ok))))
   records))

(defun yeah-kernel-handoff-test--setup-tools ()
  "Register the tools of the fixture and allow them."
  (yeah-tools-reset-for-test)
  (yeah-perm-rules-reset-for-test)
  (setq yeah-kernel-handoff-test--probe-runs 0)
  (yeah-tools-register
   (list :name "probe" :description "probe"
         :input (list (list :name "step" :type 'string))
         :handler (lambda (step)
                    (cl-incf yeah-kernel-handoff-test--probe-runs)
                    (format "the output of the probe %s" step))))
  (dolist (tool '("probe" "finish" "handoff"))
    (yeah-perm-rules-add (yeah-perm-rule-make tool "*" 'allow))))

(defun yeah-kernel-handoff-test--answer (counter callback outputs words)
  "Give CALLBACK the next scripted response of the fixture.
COUNTER is the cell that counts the answers; OUTPUTS is the list of the
output tokens the tool-call answers report, in order; after they are
spent the answer is WORDS.  Every tool-call answer asks for one probe
call and carries the continuation that plays the next answer -- the
continuation is the wire of a scripted run (the same road the i323
fixtures take), and it fires in a tick, not in the stack of the
delivery."
  (setcdr counter (1+ (cdr counter)))
  (let ((asked (cdr counter)))
    (if (<= asked (length outputs))
        (funcall callback
                 (list 'tool-call
                       (list (list :name "probe")
                             (list (format "step-%d" asked))
                             (lambda (_value)
                               (run-at-time
                                0 nil
                                (lambda ()
                                  (yeah-kernel-handoff-test--answer
                                   counter callback outputs words))))))
                 (list :yeah-usage
                       (list :input 100
                             :output (nth (1- asked) outputs)
                             :cache 0 :cached 0)))
      (funcall callback words))))

(defun yeah-kernel-handoff-test--transport (outputs words)
  "Return a scripted transport over OUTPUTS and WORDS."
  (let ((counter (cons (length outputs) 0)))
    (lambda (_prompt callback)
      (yeah-kernel-handoff-test--answer counter callback outputs words))))

(defun yeah-kernel-handoff-test--wait (control)
  "Wait until the controller of the test is idle, or twenty seconds pass."
  (let ((deadline (+ (float-time) 20)))
    (while (and (or (yeah-control-active-turn control)
                    (/= 0 (length (yeah-control-pending control))))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(defun yeah-kernel-handoff-test--percent-checkpoints (records)
  "Return the budget-checkpoint RECORDS the output-percent road wrote."
  (cl-remove-if-not (lambda (record) (plist-get record :percent)) records))

(defconst yeah-kernel-handoff-test--words
  "The continuation read the checkpoint file and finished the task."
  "The words the continuation answers with.")

(defmacro yeah-kernel-handoff-test--run (budget checkpoint-at outputs &optional body)
  "Run the chain of the fixture and return the session.
BUDGET binds `yeah-turn-default-max-output', CHECKPOINT-AT binds
`yeah-turn-output-checkpoint-at', OUTPUTS feeds the transport.  BODY
runs after the wait, with CONTROL bound; the default form returns the
session."
  `(let* ((root (make-temp-file "yeah-kernel-handoff-" t))
          (session (yeah-session-open "kernel-handoff" root))
          (yeah-turn-default-max-output ,budget)
          (yeah-turn-output-checkpoint-at ,checkpoint-at)
          (transport (yeah-kernel-handoff-test--transport
                      ,outputs yeah-kernel-handoff-test--words))
          (control (yeah-control-new session transport nil 60000 0)))
     (unwind-protect
         (progn
           (yeah-kernel-handoff-test--setup-tools)
           (yeah-control-submit control "do the large task")
           (yeah-kernel-handoff-test--wait control)
           (when-let* ((run (yeah-control-active-turn control)))
             (unless (yeah-turn-done run)
               (ignore-errors (yeah-turn-cancel run "the check is over"))))
           ,(or body 'session))
       (yeah-tools-unregister "probe")
       (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-kernel-settles-the-handoff-at-the-spent-budget ()
  "The output budget is spent at the work line: the kernel refreshes
the checkpoint the settle at 65 percent wrote and settles the handoff
itself; the crossing batch's probe is not executed, and the
continuation completes the run."
  (let ((session (yeah-kernel-handoff-test--run
                  32768 65 (list 15000 7000 6000))))
    (let* ((handoffs (yeah-kernel-handoff-test--records session "handoff"))
           (checkpoints (yeah-kernel-handoff-test--records
                         session "budget-checkpoint"))
           (percent (yeah-kernel-handoff-test--percent-checkpoints
                     checkpoints))
           (turn-ends (yeah-kernel-handoff-test--records session "turn-end"))
           (tool-ends (yeah-kernel-handoff-test--records session "tool-end"))
           (nudges (yeah-kernel-handoff-test--records session "nudge"))
           (queued (yeah-kernel-handoff-test--records session "input-queued"))
           (handoff (car handoffs))
           (path (and percent (plist-get (car percent) :path))))
      ;; The kernel settled the handoff, and the event names it.
      (should (= 1 (length handoffs)))
      (should (string-match-p "kernel settled this handoff"
                              (plist-get handoff :summary)))
      ;; The handoff names the checkpoint file, twice.
      (should path)
      (should (string-match-p (regexp-quote path)
                              (plist-get handoff :next_step)))
      (should (string-match-p (regexp-quote path)
                              (plist-get handoff :state)))
      ;; Two percent writes: the 65-percent one and the refresh at the
      ;; spent budget -- the same file, refreshed.
      (should (= 2 (length percent)))
      (should (eq 65 (plist-get (car percent) :percent)))
      (should-not (plist-get (car percent) :at_spent))
      (should (plist-get (cadr percent) :at_spent))
      (should (equal path (plist-get (cadr percent) :path)))
      (should (file-exists-p path))
      (with-temp-buffer
        (insert-file-contents path)
        (should (string-match-p "Checkpoint at the spent budget: yes"
                                (buffer-string))))
      ;; The checkpoint rode before the handoff.
      (let ((records (plist-get session :records)))
        (let ((checkpoint-index
               (cl-position (car percent) records :test #'equal))
              (handoff-index
               (cl-position handoff records :test #'equal)))
          (should (numberp checkpoint-index))
          (should (numberp handoff-index))
          (should (< checkpoint-index handoff-index))))
      (should (cl-find-if
               (lambda (record) (equal "handed-off" (plist-get record :state)))
               turn-ends))
      (should (cl-find-if
               (lambda (record) (equal "completed" (plist-get record :state)))
               turn-ends))
      ;; The crossing batch's probe did not run: two executed calls
      ;; (the batches the budget still carried), one journaled refusal
      ;; of the batch that crossed the line.
      (should (= 2 yeah-kernel-handoff-test--probe-runs))
      (should (= 2 (length (yeah-kernel-handoff-test--of-tool
                            tool-ends "probe" t))))
      (should (= 1 (length (yeah-kernel-handoff-test--of-tool
                            tool-ends "probe" :false))))
      ;; The demand road never landed beside the kernel road, and the
      ;; checkpoint notice rode once.
      (should-not (cl-find-if
                   (lambda (record)
                     (string-match-p
                      "budget of the output tokens of this run is spent"
                      (or (plist-get record :payload) "")))
                   nudges))
      (should (= 1 (length (cl-remove-if-not
                            (lambda (record) (plist-get record :path))
                            nudges))))
      ;; The controller queued the continuation itself.
      (should (= 2 (length queued)))
      (should (cl-find-if
               (lambda (record)
                 (equal 1 (plist-get (plist-get record :frozen)
                                     :micro-run-depth)))
               queued)))))

(ert-deftest yeah-turn-kernel-handoff-refreshes-a-checkpoint-the-window-skipped ()
  "The burst of one ask jumps over the 65-percent window: no checkpoint
was written at a settle, and the kernel writes it at the spent budget
and hands off from it."
  (let ((session (yeah-kernel-handoff-test--run
                  32768 65 (list 14000 14001))))
    (let* ((handoffs (yeah-kernel-handoff-test--records session "handoff"))
           (percent (yeah-kernel-handoff-test--percent-checkpoints
                     (yeah-kernel-handoff-test--records
                      session "budget-checkpoint")))
           (turn-ends (yeah-kernel-handoff-test--records session "turn-end")))
      (should (= 1 (length handoffs)))
      (should (string-match-p "kernel settled this handoff"
                              (plist-get (car handoffs) :summary)))
      ;; Exactly one percent write, and it is the kernel's refresh.
      (should (= 1 (length percent)))
      (should (plist-get (car percent) :at_spent))
      (should (file-exists-p (plist-get (car percent) :path)))
      (should (cl-find-if
               (lambda (record) (equal "handed-off" (plist-get record :state)))
               turn-ends))
      (should (cl-find-if
               (lambda (record) (equal "completed" (plist-get record :state)))
               turn-ends))
      (should (= 1 yeah-kernel-handoff-test--probe-runs)))))

(ert-deftest yeah-turn-kernel-handoff-writes-the-checkpoint-a-small-budget-never-grows ()
  "A budget below the reserve floor has no window at all: the checkpoint
threshold sits over the work line, and the kernel writes the file at
the spent budget -- the first ask -- and hands off from it."
  (let ((session (yeah-kernel-handoff-test--run
                  8192 65 (list 5000))))
    (let* ((handoffs (yeah-kernel-handoff-test--records session "handoff"))
           (percent (yeah-kernel-handoff-test--percent-checkpoints
                     (yeah-kernel-handoff-test--records
                      session "budget-checkpoint")))
           (turn-ends (yeah-kernel-handoff-test--records session "turn-end")))
      (should (= 1 (length handoffs)))
      (should (= 1 (length percent)))
      (should (plist-get (car percent) :at_spent))
      (should (cl-find-if
               (lambda (record) (equal "handed-off" (plist-get record :state)))
               turn-ends))
      (should (cl-find-if
               (lambda (record) (equal "completed" (plist-get record :state)))
               turn-ends)))))

(ert-deftest yeah-turn-kernel-handoff-demand-road-without-checkpoint ()
  "The control: with the checkpoints off the demand road stands -- the
budget nudge appears, the model is asked for the report, and no handoff
is settled."
  (let ((session (yeah-kernel-handoff-test--run
                  32768 0 (list 15000 7000 6000))))
    (let* ((handoffs (yeah-kernel-handoff-test--records session "handoff"))
           (turn-ends (yeah-kernel-handoff-test--records session "turn-end"))
           (nudges (yeah-kernel-handoff-test--records session "nudge")))
      (should (cl-find-if
               (lambda (record)
                 (string-match-p
                  "budget of the output tokens of this run is spent"
                  (or (plist-get record :payload) "")))
               nudges))
      (should (= 0 (length handoffs)))
      (should-not (cl-find-if
                   (lambda (record)
                     (equal "handed-off" (plist-get record :state)))
                   turn-ends)))))

(ert-deftest yeah-turn-kernel-handoff-a-kernel-error-ends-the-run-failed ()
  "An error of the kernel settlement ends the run as a failed run with
the reason -- it never leaves the run waiting."
  (let* ((session
          (cl-letf (((symbol-function 'yeah-handoff-tool)
                     (lambda (&rest _)
                       (signal 'user-error (list "the handoff tool broke")))))
            (yeah-kernel-handoff-test--run
             32768 65 (list 15000 7000 6000)
             (progn
               (yeah-kernel-handoff-test--wait control)
               session)))))
    (let* ((turn-ends (yeah-kernel-handoff-test--records session "turn-end"))
           (errors (yeah-kernel-handoff-test--records session "error")))
      (should (cl-find-if
               (lambda (record) (equal "failed" (plist-get record :state)))
               turn-ends))
      (should (cl-find-if
               (lambda (record)
                 (string-match-p
                  "the kernel could not settle its own handoff"
                  (format "%s" (or (plist-get record :payload)
                                   (plist-get record :reason)
                                   ""))))
               errors))
      (should (= 0 (length (yeah-kernel-handoff-test--records
                            session "handoff")))))))

;;; test-yeah-turn-kernel-handoff.el ends here
