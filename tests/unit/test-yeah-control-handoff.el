;;; test-yeah-control-handoff.el --- a handed-off run continues itself -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; Wave i119, the control half: a run that ends `handed-off' queues the
;; next micro-run as an ordinary ask in the persistent FIFO, with the
;; frozen chain metadata.  The chain is bounded; the person withdraws a
;; continuation and the chain stops; a restart loses nothing, because
;; the continuation is a file.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-control)
(require 'yeah-input)
(require 'yeah-session)
(require 'yeah-turn)
(require 'yeah-ui)

(defun yeah-control-handoff--turn (session handoff-id)
  "Return a turn of SESSION that ended `handed-off' with HANDOFF-ID."
  (let ((turn (yeah-turn--make :session session :id "t-cont")))
    (setf (yeah-turn-state turn) 'handed-off)
    (setf (yeah-turn-done turn) t)
    (setf (yeah-turn-handoff-data turn)
          (list :summary "the survey of the module is done"
                :next_step "write the report of the module"
                :state "the module map: lib/yeah-turn.el owns the loop"
                :remaining_risk "the report may name a file that moves"
                :depth 0
                :handoff-id handoff-id))
    turn))

(ert-deftest yeah-control-handoff-continuation-frozen-carries-the-chain ()
  "The frozen plist of a continuation carries the four chain keys:
the next depth, the input that queued it, the handoff that caused it,
and the original task.  Control: removing a key from
`yeah-control--continuation-frozen' reds the matching should."
  (let* ((root (make-temp-file "yeah-control-handoff-frozen-" t))
         (session (yeah-session-open "session-handoff-frozen" root))
         (input (list :id "input-the-first"
                      :kind 'ask
                      :prompt "do the large task"
                      :frozen nil)))
    (unwind-protect
        (let ((frozen (yeah-control--continuation-frozen
                       input
                       (list :handoff-id "handoff-1"))))
          (should frozen)
          (should (= 1 (plist-get frozen :micro-run-depth)))
          (should (equal "input-the-first" (plist-get frozen :parent-input-id)))
          (should (equal "handoff-1" (plist-get frozen :handoff-id)))
          (should (equal "do the large task"
                         (plist-get frozen :original-prompt))))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-control-handoff-continuation-frozen-stops-at-the-limit ()
  "The chain is bounded: the continuation a limit refuses is never
built.  With the default limit of four, a run at depth three gets no
continuation.  Control: removing the limit check from
`yeah-control--continuation-frozen' reds this test with a built
continuation."
  (let* ((root (make-temp-file "yeah-control-handoff-limit-" t))
         (session (yeah-session-open "session-handoff-limit" root))
         (input (list :id "input-deep"
                      :kind 'ask
                      :prompt "do the large task"
                      :frozen (list :micro-run-depth 3
                                    :original-prompt "do the large task"))))
    (unwind-protect
        (should (null (yeah-control--continuation-frozen
                       input (list :handoff-id "handoff-4"))))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-control-handoff-continuation-prompt-holds-the-task ()
  "The prompt of a continuation holds the original task verbatim, the
handoff summary and state, the exact next step and the micro-run
number.  Control: losing the original prompt in
`yeah-control--continuation-prompt' reds the verbatim match."
  (let* ((original "Analyse the journal of session-2-828a19 and report")
         (handoff (list :summary "read the three runs"
                        :state "the third run is the one that failed"
                        :next_step "sum the output tokens of the third run"))
         (prompt (yeah-control--continuation-prompt original handoff 2)))
    (should (string-match-p (regexp-quote original) prompt))
    (should (string-match-p (regexp-quote "read the three runs") prompt))
    (should (string-match-p
             (regexp-quote "the third run is the one that failed") prompt))
    (should (string-match-p
             (regexp-quote "sum the output tokens of the third run") prompt))
    (should (string-match-p "micro-run 2" prompt))
    ;; The continuation knows the handoff limits before it writes:
    ;; all four limits and the advice to restructure, not to trim.
    (should (string-match-p "summary <= 2048" prompt))
    (should (string-match-p "next_step <= 1024" prompt))
    (should (string-match-p "state <= 4096" prompt))
    (should (string-match-p "remaining_risk <= 512" prompt))
    (should (string-match-p "restructure" prompt))))

(ert-deftest yeah-control-handoff-continuation-prompt-is-honest-at-the-last-depth ()
  "The prompt of the last micro-run of the chain says the run is the
last one and demands an honest ending; the prompt of an earlier depth
does not carry the paragraph.  A live chain of 2026-12-15 died here:
its last run reported `completed' with 15 of 84 files covered, because
nothing told it the chain ends.  Control: dropping the honesty
paragraph from `yeah-control--continuation-prompt' reds the first
shoulds; adding it to every depth reds the last."
  (let* ((original "cover the whole report")
         (handoff (list :summary "read the plan"
                        :state "the map of the report is in notes.md"
                        :next_step "cover the files the plan lists"))
         (last (yeah-control--continuation-prompt
                original
                handoff
                (1- yeah-control-default-max-micro-runs)))
         (early (yeah-control--continuation-prompt original handoff 1)))
    (should (string-match-p "LAST micro-run" last))
    (should (string-match-p
             (regexp-quote
              (format "%d of %d"
                      (1- yeah-control-default-max-micro-runs)
                      yeah-control-default-max-micro-runs))
             last))
    (should (string-match-p "what remains undone" last))
    (should (string-match-p "Do not report the task" last))
    (should-not (string-match-p "LAST micro-run" early))))

(ert-deftest yeah-control-handoff-continuation-is-an-ordinary-ask ()
  "A handed-off run queues exactly one continuation ask with the
frozen chain keys, and the continuation is started exactly once: the
enqueue leaves the controller idle (NO-AUTO-START), and the callback's
single `yeah-control--start-next' starts it -- the run carries the
continuation input, which is the proof of the enqueue-before-start
order.  The live session of 2026-12-16 caught the race: submit's own
auto-start started the continuation inside the enqueue, the callback's
start-next answered \"a turn is already active\", and the settle of the
handed-off run recorded a phantom error after its own turn-end.  The
queue reads back from its file, so a restart loses nothing.  Control:
let submit auto-start the continuation again (drop NO-AUTO-START) and
this test reds -- the enqueue must leave no run behind; cutting the
enqueue reds it with no input carried; the callback wiring itself is
the canary's business (check-handoff-continuation reds when the call
is cut)."
  (let* ((root (make-temp-file "yeah-control-handoff-queue-" t))
         (session (yeah-session-open "session-handoff-queue" root))
         (seen nil)
         (control (yeah-control-new session
                                    (lambda (prompt _callback)
                                      (setq seen prompt)
                                      nil)
                                    nil 60000 0))
         (input (list :id "input-the-first"
                      :kind 'ask
                      :prompt "do the large task"
                      :frozen nil)))
    (unwind-protect
        (let ((yeah-input-directory root))
          (yeah-control--queue-continuation
           control input (yeah-control-handoff--turn session "handoff-1"))
          ;; The enqueue is all queue-continuation does: no run may
          ;; start inside it -- the start belongs to the callback's
          ;; single start-next (the race control).
          (should (= 1 (length (yeah-control-pending control))))
          (should (null (yeah-control-active-turn control)))
          (should (null (cl-find-if
                         (lambda (r)
                           (and (equal "error" (plist-get r :type))
                                (string-match-p "already active"
                                                (or (plist-get r :payload) ""))))
                         (plist-get session :records))))
          ;; The callback's start-next starts the queued continuation.
          (yeah-control--start-next control)
          (let ((run (yeah-control-active-turn control)))
            (should run)
            (should seen)
            (should (string-match-p
                     (regexp-quote "do the large task") seen))
            (should (string-match-p "micro-run 1" seen))
            (let* ((carried (yeah-turn-input run))
                   (frozen (plist-get carried :frozen)))
              (should (eq 'ask (plist-get carried :kind)))
              (should (= 1 (plist-get frozen :micro-run-depth)))
              (should (equal "input-the-first"
                             (plist-get frozen :parent-input-id)))
              (should (equal "handoff-1" (plist-get frozen :handoff-id)))
              (should (equal "do the large task"
                             (plist-get frozen :original-prompt))))
            ;; The queue itself is empty: the continuation was taken.
            (should (= 0 (length (yeah-control-pending control))))))
      (when-let* ((run (yeah-control-active-turn control)))
        (ignore-errors (yeah-turn-cancel run "the test is over")))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-control-handoff-chain-limit-queues-nothing ()
  "At the chain limit the controller enqueues nothing: the person
decides what happens next.  Control: removing the limit check reds
this test with a queued continuation."
  (let* ((root (make-temp-file "yeah-control-handoff-stop-" t))
         (session (yeah-session-open "session-handoff-stop" root))
         (control (yeah-control-new session
                                    (lambda (_prompt _callback) nil)
                                    nil 60000 0))
         (input (list :id "input-deep"
                      :kind 'ask
                      :prompt "do the large task"
                      :frozen (list :micro-run-depth 3
                                    :original-prompt "do the large task"))))
    (unwind-protect
        (let ((yeah-input-directory root))
          (yeah-control--queue-continuation
           control input (yeah-control-handoff--turn session "handoff-4"))
          (should (= 0 (length (yeah-control-pending control)))))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-control-handoff-ui-names-the-chain ()
  "The queue names a micro-run continuation for what it is, and a
handed-off turn-end reads as a transition, not an error.  Control:
removing the micro-run branch or the handed-off branch from
`yeah-ui--bookkeeping-text' reds the matching should."
  (let ((micro (yeah-ui--bookkeeping-text
                (list :type "input-queued"
                      :frozen (list :micro-run-depth 2))))
        (plain (yeah-ui--bookkeeping-text (list :type "input-queued")))
        (handed (yeah-ui--bookkeeping-text
                 (list :type "turn-end" :state "handed-off")))
        (done (yeah-ui--bookkeeping-text
               (list :type "turn-end" :state "completed"))))
    (should (equal "micro-run 2 queued" micro))
    (should (equal "prompt queued" plain))
    (should (equal "turn handed off to the next micro-run" handed))
    (should (equal "turn completed" done))))

;;; test-yeah-control-handoff.el ends here
