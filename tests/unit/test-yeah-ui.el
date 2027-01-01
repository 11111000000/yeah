;;; test-yeah-ui.el --- ERT tests for the pure UI projection -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;; Observable projection contracts, including new envelopes and legacy logs.

;;; Code:

(require 'cl-lib)
(require 'ert)
(require 'yeah-ui)
(require 'yeah-ui-fixtures
         (expand-file-name "tests/support/yeah-ui-fixtures.el"))

(defun yeah-ui-test--blocks (view kind)
  "Return blocks of KIND from VIEW."
  (cl-remove-if-not (lambda (block) (eq kind (plist-get block :kind)))
                    (plist-get view :blocks)))

(defun yeah-ui-test--one-block (view kind)
  "Return the single block of KIND from VIEW."
  (let ((blocks (yeah-ui-test--blocks view kind)))
    (should (= 1 (length blocks)))
    (car blocks)))

(ert-deftest yeah-ui-view-correlates-parallel-same-name-tools-by-id ()
  (let* ((view (yeah-ui-view (yeah-ui-fixture-parallel)))
         (calls (plist-get view :calls))
         (first (nth 0 calls))
         (second (nth 1 calls))
         (activity (yeah-ui-test--one-block view :activity)))
    (should (= 2 (length calls)))
    (should (equal (mapcar (lambda (call) (plist-get call :id)) calls)
                   '("call-a" "call-b")))
    (should (equal (mapcar (lambda (call) (plist-get call :name)) calls)
                   '("probe" "probe")))
    (should (equal (plist-get first :args) '("/tmp/a")))
    (should (equal (plist-get second :args) '("/tmp/b")))
    (should (equal (plist-get first :result) "first result"))
    (should (equal (plist-get second :result) "second result"))
    (should (equal (mapcar (lambda (call) (plist-get call :request-id)) calls)
                   '(2 5)))
    (should (equal (mapcar (lambda (call) (plist-get call :event-id)) calls)
                   '(9 8)))
    (should (equal (mapcar (lambda (call) (plist-get call :state)) calls)
                   '(done done)))
    (should (plist-get first :ok))
    (should (equal (plist-get second :artifacts) '("/tmp/second.out")))
    (should (eq (plist-get second :truncated) t))
    (should (equal (plist-get second :metadata) '(:exit-status 0)))
    (should (equal (plist-get activity :children) calls))
    (should (eq (nth 0 (plist-get activity :children)) first))
    (should (eq (nth 1 (plist-get activity :children)) second))
    (should (equal (plist-get view :pending) (plist-get view :pending-approvals)))
    (should (eq (plist-get view :pending) (plist-get view :pending-approvals)))
    (should (= 0 (plist-get (plist-get view :status) :active-tool-count)))
    (should (eq 'completed (plist-get (plist-get view :status) :state)))
    (should (equal (plist-get view :capabilities) '(:ask :cancel)))))

(ert-deftest yeah-ui-view-folds-a-session-model-record-into-the-session ()
  "The model of a session is its state: the journal names it, and the
view reads it, so the header of the journal can show the model."
  (let ((view (yeah-ui-view
               (list (list :type "header" :id 0 :session_id "s1"
                           :timestamp "2026-12-04T00:00:00+0000")
                     (list :type "session-model" :id 1
                           :model "glm/glm-5.3-flash")))))
    (should (equal "glm/glm-5.3-flash"
                   (plist-get (plist-get view :session) :model))))
  ;; a later record wins: the session runs on the model it changed to
  (let ((view (yeah-ui-view
               (list (list :type "session-model" :id 1 :model "first")
                     (list :type "session-model" :id 2 :model "second")))))
    (should (equal "second" (plist-get (plist-get view :session) :model)))))

(ert-deftest yeah-ui-view-preserves-session-metadata-and-compatibility-fields ()
  (let* ((view (yeah-ui-view (yeah-ui-fixture-parallel)))
         (session (plist-get view :session)))
    (should (equal session '(:id "fixture-session" :title "Parallel fixture"
                             :project "/tmp/project" :placement "service"
                             :profile "build" :model "fake-model")))
    (should (equal (mapcar (lambda (entry) (plist-get entry :role))
                           (plist-get view :transcript))
                   '("user" "assistant")))
    (should (equal (mapcar (lambda (entry) (plist-get entry :text))
                           (plist-get view :transcript))
                   '("run both" "both finished")))
    (dolist (entry (plist-get view :transcript))
      (should (memq (plist-get entry :kind) '(:user :assistant))))
    (let ((usage (plist-get view :usage)))
      (should (= 12 (plist-get usage :input)))
      (should (= 7 (plist-get usage :output)))
      (should (eq (plist-get usage :reported-p) t))
      (should (equal (cl-loop for (key _value) on usage by #'cddr collect key)
                     '(:input :output :reported-p :estimated))))
    (should (numberp (plist-get (plist-get view :usage) :estimated)))
    (should (> (plist-get (plist-get view :usage) :estimated) 0))))

(ert-deftest yeah-ui-view-legacy-unique-fallback-is-deterministic ()
  (let* ((records (yeah-ui-fixture-legacy))
         (view (yeah-ui-view records))
         (call (car (plist-get view :calls))))
    (should (= 1 (length (plist-get view :calls))))
    (should (equal (plist-get call :id) "legacy-tool:2"))
    (should (eq (plist-get call :correlation) 'legacy))
    (should (equal (plist-get call :args) '("/tmp/legacy")))
    (should (eq (plist-get call :state) 'done))
    (should (plist-get call :ok))
    (should (equal (plist-get call :result) "legacy result"))
    (should (= 2 (plist-get call :request-id)))
    (should (= 5 (plist-get call :event-id)))
    (should (equal (plist-get (plist-get view :session) :id) "legacy-session"))
    (should (equal (plist-get (plist-get view :session) :title)
                   "legacy question"))))

(ert-deftest yeah-ui-view-legacy-ambiguity-is-unknown-not-guessed ()
  (let* ((view (yeah-ui-view (yeah-ui-fixture-legacy-ambiguous)))
         (calls (plist-get view :calls))
         (fallbacks (cl-remove-if-not
                     (lambda (block)
                       (eq (plist-get block :fallback-reason)
                           'ambiguous-tool-correlation))
                     (plist-get view :blocks))))
    (should (= 2 (length calls)))
    (dolist (call calls)
      (should (eq (plist-get call :state) 'unknown))
      (should (eq (plist-get call :correlation) 'ambiguous))
      (should-not (plist-get call :result))
      (should-not (plist-get call :ok)))
    (should (= 1 (length fallbacks)))
    (should (equal (plist-get (car fallbacks) :event-type) "tool-end"))
    (should (equal (plist-get (plist-get (car fallbacks) :record) :payload)
                   "unassignable result"))
    (should (= 0 (plist-get (plist-get view :status) :active-tool-count)))))

(ert-deftest yeah-ui-view-legacy-permission-ambiguity-is-unknown ()
  (let* ((records
          (list
           (list :type "header" :id 0 :session_id "legacy-approvals")
           (list :type "user-message" :id 1 :payload "run both")
           (list :type "tool-request" :id 2 :tool "probe" :args "(\"target\")")
           (list :type "tool-request" :id 3 :tool "probe" :args "(\"target\")")
           (list :type "permission-request" :id 4
                 :action "probe" :resource "target")
           (list :type "permission-request" :id 5
                 :action "probe" :resource "target")
           (list :type "permission-decision" :id 6
                 :action "probe" :resource "target" :effect "allow")))
         (view (yeah-ui-view records)))
    (dolist (call (plist-get view :calls))
      (should (eq (plist-get call :state) 'unknown))
      (should (eq (plist-get call :correlation) 'ambiguous)))
    (dolist (approval (yeah-ui-test--blocks view :approval))
      (should (eq (plist-get approval :state) 'unknown))
      (should (eq (plist-get approval :correlation) 'ambiguous)))
    (should-not (plist-get view :pending-approvals))
    (should (eq (plist-get (plist-get view :status) :state) 'unknown))
    (let ((fallback (yeah-ui-test--one-block view :event)))
      (should (eq (plist-get fallback :fallback-reason)
                  'ambiguous-permission-correlation)))))

(ert-deftest yeah-ui-view-shows-a-run-that-never-finished ()
  "A supervised run that spent its nudge budget without the model finishing
is visible: the view says `unfinished' and shows the reason, and it never
shows the run as finished."
  (let* ((view (yeah-ui-view (yeah-ui-fixture-unfinished)))
         (blocks (plist-get view :blocks))
         (unfinished (cl-find-if (lambda (block)
                                    (eq (plist-get block :kind) :unfinished))
                                  blocks)))
    (should (eq (plist-get (plist-get view :status) :state) 'unfinished))
    (should unfinished)
    (should (equal (plist-get unfinished :reason)
                    "the nudge budget was spent"))
    (should-not (cl-find-if (lambda (block)
                              (eq (plist-get block :kind) :finish))
                            blocks))
    (should-not (eq (plist-get (plist-get view :status) :state) 'completed))))

(ert-deftest yeah-ui-view-links-child-lineage-and-finish ()
  (let* ((view (yeah-ui-view (yeah-ui-fixture-child)))
         (spawn (yeah-ui-test--one-block view :spawn))
         (end (yeah-ui-test--one-block view :child-end))
         (finish (yeah-ui-test--one-block view :finish)))
    (should (equal (plist-get spawn :lineage-id) "fixture-session.child"))
    (should (equal (plist-get end :lineage-id) "fixture-session.child"))
    (should (= 2 (plist-get spawn :spawn-id)))
    (should (= 2 (plist-get end :spawn-id)))
    (should (= 3 (plist-get spawn :child-end-id)))
    (should (= 2 (plist-get end :parent-event-id)))
    (should (eq (plist-get spawn :state) 'done))
    (should (eq (plist-get end :state) 'done))
    (should (plist-get end :ok))
    (should (equal (plist-get spawn :summary) "child summary"))
    (should (equal (plist-get finish :summary) "finished"))
    (should (eq (plist-get (plist-get view :status) :state) 'completed))))

(ert-deftest yeah-ui-view-deferred-permission-stays-pending-until-final-decision ()
  (let* ((records (yeah-ui-fixture-deferred))
         (deferred-view (yeah-ui-view records))
         (approval (yeah-ui-test--one-block deferred-view :approval))
         (call (car (plist-get deferred-view :calls))))
    (should (eq (plist-get approval :state) 'deferred))
    (should (equal (plist-get approval :effect) "defer"))
    (should (equal (plist-get approval :deferred-request-id) "permission-7"))
    (should (= 4 (plist-get approval :defer-event-id)))
    (should-not (plist-get approval :decision-id))
    (should (equal (plist-get deferred-view :pending-approvals) (list approval)))
    (should (eq (plist-get deferred-view :pending)
                (plist-get deferred-view :pending-approvals)))
    (should (eq (plist-get call :state) 'awaiting-approval))
    (should (= 0 (plist-get (plist-get deferred-view :status)
                            :active-tool-count)))
    (should (eq (plist-get (plist-get deferred-view :status) :state)
                'awaiting-approval))
    (let* ((final-records
            (append records
                    (list
                     (yeah-ui-fixture-event
                      5 "permission-decision"
                      :tool_call_id "call-deferred" :parent_event_id 4
                      :action "probe" :resource "target" :effect "allow")
                     (yeah-ui-fixture-event
                      6 "tool-end"
                      :tool_call_id "call-deferred" :parent_event_id 2
                      :tool "probe" :ok t :payload "approved result")
                     (yeah-ui-fixture-event 7 "finish" :summary "done"))))
           (final-view (yeah-ui-view final-records))
           (final-approval (yeah-ui-test--one-block final-view :approval))
           (final-call (car (plist-get final-view :calls))))
      (should (eq (plist-get final-approval :state) 'approved))
      (should (= 5 (plist-get final-approval :decision-id)))
      (should (equal (plist-get final-approval :deferred-request-id)
                     "permission-7"))
      (should-not (plist-get final-view :pending-approvals))
      (should (eq (plist-get final-call :state) 'done))
      (should (equal (plist-get final-call :result) "approved result"))
      (should (= 6 (plist-get final-call :event-id)))
      (should (eq (plist-get (plist-get final-view :status) :state) 'completed)))))

(ert-deftest yeah-ui-view-tracks-pending-approvals-and-inputs-in-order ()
  (let* ((records (yeah-ui-fixture-pending))
         (queued-view (yeah-ui-view (cl-subseq records 0 4)))
         (view (yeah-ui-view records))
         (approval (yeah-ui-test--one-block view :approval))
         (call (car (plist-get view :calls))))
    (should (equal (mapcar (lambda (input) (plist-get input :id))
                           (plist-get queued-view :pending-inputs))
                   '("input-b" "input-a")))
    (should (equal (mapcar (lambda (input) (plist-get input :id))
                           (plist-get view :pending-inputs))
                   '("input-a")))
    (should (equal (plist-get (car (plist-get view :pending-inputs)) :kind)
                   "steering"))
    (should (eq (plist-get approval :state) 'pending))
    (should (eq (plist-get call :state) 'awaiting-approval))
    (should (equal (plist-get view :pending) (list approval)))
    (should (eq (plist-get view :pending) (plist-get view :pending-approvals)))
    (should (eq (plist-get (plist-get view :status) :state) 'awaiting-approval))
    (should (= 1 (plist-get (plist-get view :status)
                            :pending-approval-count)))
    ;; the count falls when the decision resolves the approval
    (should (= 0 (plist-get (plist-get (yeah-ui-view
                                        (yeah-ui-fixture-parallel))
                                       :status)
                            :pending-approval-count)))
    (should (equal (plist-get view :capabilities)
                   '(:ask :steer :permissions :pending)))))

(ert-deftest yeah-ui-view-unknown-usage-is-not-zero ()
  (let ((usage (plist-get (yeah-ui-view (yeah-ui-fixture-without-usage)) :usage)))
    (should-not (plist-get usage :input))
    (should-not (plist-get usage :output))
    (should-not (plist-get usage :reported-p))
    (should (numberp (plist-get usage :estimated)))
    (should (> (plist-get usage :estimated) 0))))

(ert-deftest yeah-ui-view-distinguishes-reported-zero-from-missing-output ()
  (let* ((records (append (yeah-ui-fixture-without-usage)
                          (list (yeah-ui-fixture-event 3 "usage"
                                                       :input 0 :output nil))))
         (usage (plist-get (yeah-ui-view records) :usage)))
    (should (= 0 (plist-get usage :input)))
    (should-not (plist-get usage :output))
    (should (eq (plist-get usage :reported-p) t))))

(ert-deftest yeah-ui-view-covers-all-block-kinds-and-generic-fallback ()
  (let* ((view (yeah-ui-view (yeah-ui-fixture-block-kinds)))
         (activity (yeah-ui-test--one-block view :activity))
         (kinds (append (mapcar (lambda (block) (plist-get block :kind))
                                (plist-get view :blocks))
                        (mapcar (lambda (call) (plist-get call :kind))
                                (plist-get activity :children)))))
    (dolist (kind '(:user :assistant :reasoning :activity :tool :approval
                    :compaction :pruning :steering :nudge :cancel :finish :error
                    :spawn :child-end :input-withdrawn :event))
      (should (memq kind kinds)))
    (let ((fallback (yeah-ui-test--one-block view :event)))
      (should (equal (plist-get fallback :event-type) "future-event"))
      (should (equal (plist-get (plist-get fallback :record) :payload)
                     "preserve me")))
    (should (eq (plist-get (yeah-ui-test--one-block view :spawn) :state) 'failed))
    (should (eq (plist-get (plist-get view :status) :state) 'failed))
    (should (equal (plist-get (plist-get view :status) :error) "broken"))))

(ert-deftest yeah-ui-view-is-repeatable-and-does-not-mutate-records ()
  (let* ((records (yeah-ui-fixture-parallel))
         (before (copy-tree records))
         (expected (yeah-ui-view records)))
    (should (equal records before))
    (dotimes (_ 20)
      (should (equal (yeah-ui-view records) expected)))
    (should (equal (mapcar (lambda (call) (plist-get call :id))
                   (plist-get expected :calls))
                   '("call-a" "call-b")))))

(ert-deftest yeah-ui-view-a-cancel-settles-the-questions-it-leaves-behind ()
  "A cancelled run's unanswered question leaves the queue with its
reason, and the next prompt of the session is not read as a waiting
approval."
  (let* ((records (append (yeah-ui-fixture-deferred)
                          (list (yeah-ui-fixture-event 5 "cancel"
                                                       :payload "cancelled by user"))))
         (cancelled (yeah-ui-view records))
         (approval (yeah-ui-test--one-block cancelled :approval)))
    (should (eq (plist-get approval :state) 'abandoned))
    (should (plist-get approval :reason))
    (should-not (plist-get cancelled :pending-approvals))
    (should (eq (plist-get (plist-get cancelled :status) :state) 'cancelled))
    (let ((view (yeah-ui-view
                 (append records
                         (list (yeah-ui-fixture-event 6 "user-message"
                                                      :payload "and now?"))))))
      (should (= 0 (plist-get (plist-get view :status) :pending-approval-count)))
      (should (eq (plist-get (plist-get view :status) :state) 'running)))))

(ert-deftest yeah-ui-view-a-turn-that-ends-on-its-tool-is-completed ()
  "A journal that ends on tool-end and turn-end is a finished turn,
not a run that is still working."
  (let ((view (yeah-ui-view
               (list (yeah-ui-fixture-header)
                     (yeah-ui-fixture-event 1 "user-message" :payload "go")
                     (yeah-ui-fixture-event 2 "tool-request"
                                            :tool_call_id "call-1"
                                            :tool "probe" :args '("x"))
                     (yeah-ui-fixture-event 3 "tool-end"
                                            :tool_call_id "call-1"
                                            :tool "probe" :ok t :payload "out")
                     (yeah-ui-fixture-event 4 "turn-end" :state "ended")
                     (yeah-ui-fixture-event 5 "usage-summary"
                                            :input 10 :output 5)))))
    (should (eq (plist-get (plist-get view :status) :state) 'completed))
    (should (= 0 (plist-get (plist-get view :status) :active-tool-count)))))

(ert-deftest yeah-ui-view-a-service-exit-settles-a-run-still-working ()
  "A service that stopped under a working run names the run
unfinished, and the call it never came back from is unknown."
  (let ((view (yeah-ui-view
               (list (yeah-ui-fixture-header)
                     (yeah-ui-fixture-event 1 "user-message" :payload "go")
                     (yeah-ui-fixture-event 2 "tool-request"
                                            :tool_call_id "call-1"
                                            :tool "probe" :args '("x"))
                     (yeah-ui-fixture-event 3 "service-exit"
                                            :reason "the service stopped")))))
    (should (eq (plist-get (plist-get view :status) :state) 'unfinished))
    (should (eq (plist-get (car (plist-get view :calls)) :state) 'unknown))
    (should (= 0 (plist-get (plist-get view :status) :active-tool-count)))))

(ert-deftest yeah-ui-view-the-sweeps-word-settles-a-dead-run ()
  "A journal the sweep marked orphaned reads unfinished, and the
question its dead run owed leaves the queue, its call refused."
  (let* ((view (yeah-ui-view
                (append (yeah-ui-fixture-deferred)
                        (list (yeah-ui-fixture-event 5 "session-orphaned"
                                                     :last-type "permission-decision")))))
         (approval (yeah-ui-test--one-block view :approval))
         (call (car (plist-get view :calls))))
    (should (eq (plist-get (plist-get view :status) :state) 'unfinished))
    (should (eq (plist-get approval :state) 'abandoned))
    (should (eq (plist-get call :state) 'refused))
    (should-not (plist-get view :pending-approvals))))

(ert-deftest yeah-ui-view-a-handed-off-turn-keeps-its-run-alive ()
  "A turn that hands off continues the run in the next micro-run:
nothing is over, and a question the run carries stays owed."
  (let* ((view (yeah-ui-view
                (append (yeah-ui-fixture-deferred)
                        (list (yeah-ui-fixture-event 5 "turn-end"
                                                     :state "handed-off"))))))
    (should (eq (plist-get (plist-get view :status) :state) 'awaiting-approval))
    (should (= 1 (length (plist-get view :pending-approvals))))))

(provide 'test-yeah-ui)
;;; test-yeah-ui.el ends here

(ert-deftest yeah-ui-bookkeeping-records-become-quiet-blocks ()
  "The machinery of a run becomes one quiet line per record, never a plist."
  (let* ((view (yeah-ui-view
                (list (list :type "input-queued" :id 1)
                      (list :type "input-taken" :id 2)
                      (list :type "turn-start" :id 3)
                      (list :type "turn-end" :id 4 :state "completed")
                      (list :type "usage-summary" :id 5 :input 100 :output 20
                            :model "glm-5.3-flash")
                      (list :type "todo" :id 6 :items
                            (list (list :text "a" :status "done")
                                  (list :text "b" :status "pending"))))))
         (blocks (plist-get view :blocks)))
    (should (cl-every (lambda (block) (eq :bookkeeping (plist-get block :kind)))
                      blocks))
    (should (equal (mapcar (lambda (block) (plist-get block :text)) blocks)
                   '("prompt queued" "prompt taken" "turn started"
                     "turn completed" "100 in / 20 out total · glm-5.3-flash"
                     "todo: 1 of 2 done")))
    (should (equal (plist-get (nth 4 blocks) :event-type) "usage-summary"))))

(ert-deftest yeah-ui-stall-records-become-quiet-blocks ()
  "A stall of the main thread is health telemetry, not conversation:
the chat view carries one dimmed line with the duration, and the
event never renders as a top-level message.  The phone walk of
2026-12-23 saw a session whose every visible line was
`main-thread-stall event'."
  (let* ((view (yeah-ui-view
                (list (list :type "main-thread-stall" :id 1
                            :duration_ms 2300)
                      (list :type "main-thread-stall" :id 2
                            :duration_ms 4100))))
         (blocks (plist-get view :blocks)))
    (should (= 2 (length blocks)))
    (should (cl-every (lambda (block) (eq :bookkeeping (plist-get block :kind)))
                      blocks))
    (should (equal (mapcar (lambda (block) (plist-get block :text)) blocks)
                   '("main thread stalled 2.3 s"
                     "main thread stalled 4.1 s")))
    (should (equal (mapcar (lambda (block) (plist-get block :event-type)) blocks)
                   '("main-thread-stall" "main-thread-stall")))
    (should (= 0 (length (yeah-ui-test--blocks view :event))))))

(ert-deftest yeah-ui-steering-queue-lines-carry-the-text ()
  "A steering input is named for what it carries: the queue lines show
the steering kind and its text, so the person reads what they sent into
a live run (the walk of 2026-12-18 saw only 'prompt queued').  A plain
ask keeps its quiet line."
  (let* ((view (yeah-ui-view
                (list (list :type "input-queued" :id 1 :kind "steering"
                            :prompt "Stop after the next file. Do not read the remaining ones.")
                      (list :type "input-taken" :id 2 :kind "steering"
                            :prompt "Stop after the next file.")
                      (list :type "input-queued" :id 3 :kind "ask"
                            :prompt "a plain ask"))))
         (blocks (plist-get view :blocks))
         (texts (mapcar (lambda (block) (plist-get block :text)) blocks)))
    (should (equal (nth 0 texts)
                   "steering queued: Stop after the next file. Do not read the remaining ones."))
    (should (equal (nth 1 texts) "steering taken: Stop after the next file."))
    (should (equal (nth 2 texts) "prompt queued"))))

(ert-deftest yeah-ui-long-failed-tool-payload-is-shortened-for-the-person ()
  "A failed tool whose payload is a paragraph of kernel guidance shows
its first lines plus a pointer to the journal; the full text stays on
the record of the run.  A successful payload is never shortened."
  (let* ((long-text (concat "The call was refused: " (make-string 400 ?x)))
         (view (yeah-ui-view
                (list (list :type "tool-request" :id 1 :tool_call_id "c1"
                            :tool "finish" :args "(summary)")
                      (list :type "tool-end" :id 2 :tool_call_id "c1"
                            :tool "finish" :ok nil :payload long-text))))
         (blocks (plist-get view :blocks))
         (activity (seq-find (lambda (block)
                               (eq :activity (plist-get block :kind)))
                             blocks))
         (tool-block (and activity
                          (car (plist-get activity :children)))))
    (should tool-block)
    (let ((result (plist-get tool-block :result)))
      (should (stringp result))
      (should (< (length result) (length long-text)))
      (should (string-prefix-p "The call was refused:" result))
      (should (string-suffix-p "the journal of the session" result)))))

(ert-deftest yeah-ui-permission-auto-names-what-ran-without-a-question ()
  "An auto-allowed permission becomes one quiet line that names the
action and the resource: the person can tell a check from a guess (the
walk of 2026-12-18 could not)."
  (let* ((view (yeah-ui-view
                (list (list :type "permission-auto" :id 1
                            :action "read" :resource "notes.txt"
                            :effect "allow"))))
         (blocks (plist-get view :blocks)))
    (should (cl-every (lambda (block) (eq :bookkeeping (plist-get block :kind)))
                      blocks))
    (should (equal (mapcar (lambda (block) (plist-get block :text)) blocks)
                   '("read notes.txt · allowed without a question")))))

(ert-deftest yeah-ui-permission-auto-settles-the-request-the-async-road-wrote ()
  "The async road writes the permission-request before it asks, and an
immediate auto allow answers with one permission-auto record (waves
i116/i50): the projection must settle that request, not carry it as a
question forever owed -- the phone walk of 2026-12-29 read
awaiting-approval·20 for twenty auto-allowed calls."
  (let* ((records
          (list
           (yeah-ui-fixture-header)
           (yeah-ui-fixture-event 1 "user-message" :payload "run it")
           (yeah-ui-fixture-event 2 "tool-request"
                                  :tool_call_id "call-auto"
                                  :tool "probe" :args '("target"))
           (yeah-ui-fixture-event 3 "permission-request"
                                  :tool_call_id "call-auto" :parent_event_id 2
                                  :action "probe" :resource "target")
           (yeah-ui-fixture-event 4 "permission-auto"
                                  :tool_call_id "call-auto" :parent_event_id 2
                                  :action "probe" :resource "target"
                                  :effect "allow")))
         (view (yeah-ui-view records))
         (approval (yeah-ui-test--one-block view :approval))
         (call (car (plist-get view :calls))))
    (should (eq (plist-get approval :state) 'approved))
    (should (plist-get approval :auto))
    (should (equal (plist-get approval :effect) "allow"))
    (should (= 4 (plist-get approval :decision-id)))
    (should-not (plist-get view :pending-approvals))
    (should (= 0 (plist-get (plist-get view :status) :pending-approval-count)))
    (should (eq (plist-get call :state) 'running))
    (should (eq (plist-get (plist-get view :status) :state) 'running))
    ;; the call still finishes through its own tool-end and finish
    (let* ((done (yeah-ui-view
                  (append records
                          (list (yeah-ui-fixture-event
                                 5 "tool-end" :tool_call_id "call-auto"
                                 :parent_event_id 2 :tool "probe"
                                 :ok t :payload "result")
                                (yeah-ui-fixture-event 6 "finish"
                                                       :summary "done")))))
           (done-call (car (plist-get done :calls))))
      (should (eq (plist-get done-call :state) 'done))
      (should (eq (plist-get (plist-get done :status) :state) 'completed)))))

(ert-deftest yeah-ui-permission-auto-settles-only-its-own-call ()
  "An auto record settles the one question of its own tool_call_id and
leaves a different call's question owed: correlation is by the stable
id, never a guess across calls."
  (let* ((view (yeah-ui-view
                (list
                 (yeah-ui-fixture-header)
                 (yeah-ui-fixture-event 1 "tool-request"
                                        :tool_call_id "call-a"
                                        :tool "probe" :args '("a"))
                 (yeah-ui-fixture-event 2 "permission-request"
                                        :tool_call_id "call-a" :parent_event_id 1
                                        :action "probe" :resource "a")
                 (yeah-ui-fixture-event 3 "tool-request"
                                        :tool_call_id "call-b"
                                        :tool "probe" :args '("b"))
                 (yeah-ui-fixture-event 4 "permission-request"
                                        :tool_call_id "call-b" :parent_event_id 3
                                        :action "probe" :resource "b")
                 (yeah-ui-fixture-event 5 "permission-auto"
                                        :tool_call_id "call-a" :parent_event_id 1
                                        :action "probe" :resource "a"
                                        :effect "allow"))))
         (approvals (yeah-ui-test--blocks view :approval)))
    (should (= 2 (length approvals)))
    (should (eq (plist-get (nth 0 approvals) :state) 'approved))
    (should (eq (plist-get (nth 1 approvals) :state) 'pending))
    (should (= 1 (length (plist-get view :pending-approvals))))
    (should (eq (plist-get (plist-get view :status) :state)
                'awaiting-approval))))

(ert-deftest yeah-ui-auto-grants-sit-between-the-calls-they-answer ()
  "An auto grant keeps its place in the stream: the activity ends after
the call it answers, the quiet line follows it, and the next call
continues the same activity without a second Activity heading."
  (let* ((view (yeah-ui-view
                (list
                 (yeah-ui-fixture-header)
                 (yeah-ui-fixture-event 1 "user-message" :payload "run both")
                 (yeah-ui-fixture-event 2 "tool-request"
                                        :tool_call_id "call-a"
                                        :tool "probe" :args '("a"))
                 (yeah-ui-fixture-event 3 "permission-auto"
                                        :tool_call_id "call-a"
                                        :action "probe" :resource "a"
                                        :effect "allow")
                 (yeah-ui-fixture-event 4 "tool-request"
                                        :tool_call_id "call-b"
                                        :tool "probe" :args '("b"))
                 (yeah-ui-fixture-event 5 "permission-auto"
                                        :tool_call_id "call-b"
                                        :action "probe" :resource "b"
                                        :effect "allow"))))
         (blocks (plist-get view :blocks))
         (activities (yeah-ui-test--blocks view :activity))
         (grants (yeah-ui-test--blocks view :bookkeeping)))
    (should (equal (mapcar (lambda (block) (plist-get block :kind)) blocks)
                   '(:user :activity :bookkeeping :activity :bookkeeping)))
    (should (= 2 (length activities)))
    (should-not (plist-get (nth 0 activities) :continued))
    (should (plist-get (nth 1 activities) :continued))
    (should (equal (mapcar (lambda (block)
                             (plist-get (car (plist-get block :children)) :id))
                           activities)
                   '("call-a" "call-b")))
    (should (equal (mapcar (lambda (block) (plist-get block :text)) grants)
                   '("probe a · allowed without a question"
                     "probe b · allowed without a question")))))

(ert-deftest yeah-ui-request-started-is-quiet-bookkeeping ()
  "The boundary of a model request is machinery: a bookkeeping line the
chat toggle governs, not a generic event name on every request."
  (let* ((view (yeah-ui-view
                (list (yeah-ui-fixture-header)
                      (yeah-ui-fixture-event 1 "request-started"))))
         (block (yeah-ui-test--one-block view :bookkeeping)))
    (should (equal (plist-get block :event-type) "request-started"))
    (should (equal (plist-get block :text) "model request started"))
    (should-not (yeah-ui-test--blocks view :event))))

(ert-deftest yeah-ui-unknown-record-carries-a-quiet-line-not-a-plist ()
  "A record the projection cannot interpret still names itself in words."
  (let* ((view (yeah-ui-view
                (list (list :type "frobnicate" :id 1
                            :mystery (list :deep (list :data))))))
         (block (car (plist-get view :blocks))))
    (should (eq :event (plist-get block :kind)))
    (should (equal (plist-get block :text) "frobnicate event"))
    (should-not (string-match-p "mystery" (plist-get block :text)))))

(ert-deftest yeah-ui-a-session-title-is-a-line-not-a-prompt ()
  "A session without a title names itself by the first line of the
person's first words, not by the whole prompt."
  (let* ((view (yeah-ui-view
                (list (list :type "user-message" :id 1
                            :payload "Первый абзац названия.\n\nДальше идёт очень длинное тело запроса, которое не должно попадать в заголовок сессии."))))
         (title (plist-get (plist-get view :session) :title)))
    (should (equal title "Первый абзац названия."))))

(ert-deftest yeah-ui-a-long-first-line-is-cut-to-sixty-columns ()
  (let* ((view (yeah-ui-view
                (list (list :type "user-message" :id 1
                            :payload (make-string 200 ?x)))))
         (title (plist-get (plist-get view :session) :title)))
    (should (<= (string-width title) 60))
    (should (string-suffix-p "…" title))))
