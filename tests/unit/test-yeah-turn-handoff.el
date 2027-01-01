;;; test-yeah-turn-handoff.el --- the handoff ends a run as a transition -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; Wave i119: a run that cannot fit its output budget ends itself with
;; `handoff' and the chain continues.  The tests here hold the kernel
;; half of that contract: the run ends in the terminal state
;; `handed-off', the journal carries the handoff event with the frozen
;; chain fields, the tool refuses a field over its limit, and the
;; warning of the output budget refuses every tool that does not end
;; the run.
;;
;; The event vocabulary of `handoff' belongs to the journal track of
;; the wave; these tests bind it locally, so the kernel half is tested
;; against the frozen contract and not against a stub of the journal.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-builtins)
(require 'yeah-events)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defconst yeah-handoff-test--vocabulary-entry
  '((:type "handoff"
     :required (:summary :next_step :state :remaining_risk
               :depth :parent_input_id)))
  "The frozen contract of the handoff event, as the journal track owns it.")

(defun yeah-handoff-test--records (session type)
  "Return the records of TYPE the journal of SESSION holds, in order."
  (cl-loop
   for r in (plist-get session :records)
   when (equal (plist-get r :type) type)
   collect r))

(defun yeah-handoff-test--wait (turn)
  "Wait until TURN is done, or ten seconds pass."
  (let ((deadline (+ (float-time) 10)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(defun yeah-handoff-test--register-handoff ()
  "Make sure the real handoff tool of the built-ins is registered.
The registry of a fresh kernel already holds the built-ins: the
registration is idempotent and the tool is never unregistered, for it
belongs to the built-ins the way `finish' does."
  (unless (yeah-tools-get "handoff")
    (let ((spec (cl-find-if
                 (lambda (s) (equal "handoff" (plist-get s :name)))
                 (yeah-builtins-specs))))
      (should spec)
      (yeah-tools-register spec)))
  "handoff")

(defun yeah-handoff-test--register-probe ()
  "Register a fake `probe' tool and return its name."
  (when (yeah-tools-get "probe")
    (yeah-tools-unregister "probe"))
  (yeah-tools-register
   (list :name "probe" :description "A tool that runs." :input nil
         :handler (lambda () "the probe ran")))
  "probe")

(ert-deftest yeah-turn-handoff-ends-run-as-handed-off ()
  "A run whose model calls `handoff' ends in `handed-off', not in
failure: the event carries the contract fields, the chain metadata
travels from the frozen input, and the tool result is not refused by
the delivery guard though no message text was ever delivered.
Control: removing the `handoff' transition from `yeah-loop' reds the
state check; removing the event write reds the event check; making the
delivery guard judge handoff batches reds the tool-end check."
  (let* ((root (make-temp-file "yeah-handoff-end-" t))
         (session (yeah-session-open "session-handoff-end" root))
         (asks 0)
         (turn nil)
         (yeah-perm--rules (list (yeah-perm-rule-make "*" "*" 'allow))))
    (unwind-protect
        (let ((yeah-events--vocabulary
               (append yeah-events--vocabulary
                       yeah-handoff-test--vocabulary-entry)))
          (yeah-handoff-test--register-handoff)
          (setq turn
                (yeah-turn-run
                 session "do the large task"
                 (lambda (_prompt callback)
                   (setq asks (1+ asks))
                   ;; One ask, one handoff: the model hands the task on.
                   (funcall callback
                            (list 'tool-call
                                  (list (list :name "handoff")
                                        (list "the survey of the module is done"
                                              "write the report of the module"
                                              "the module map: lib/yeah-turn.el owns the loop"
                                              "the report may name a file that moves")
                                        nil))))
                 nil 60000 3
                 ;; The frozen input of a continuation: depth 2 of a
                 ;; chain that started at an input the queue named.
                 nil nil
                 (list :id "input-parent"
                       :kind 'ask
                       :prompt "do the large task"
                       :frozen (list :micro-run-depth 2))))
          (yeah-handoff-test--wait turn)
          (should (eq (yeah-turn-state turn) 'handed-off))
          (should (yeah-turn-done turn))
          ;; The turn-end names the transition, not a failure.
          (let ((end (car (yeah-handoff-test--records session "turn-end"))))
            (should end)
            (should (equal "handed-off" (plist-get end :state))))
          ;; The event carries the contract and the chain metadata.
          (let ((event (car (yeah-handoff-test--records session "handoff"))))
            (should event)
            (should (equal "the survey of the module is done"
                           (plist-get event :summary)))
            (should (equal "write the report of the module"
                           (plist-get event :next_step)))
            (should (equal 2 (plist-get event :depth)))
            (should (equal "input-parent" (plist-get event :parent_input_id))))
          ;; The controller reads the settled handoff from the turn.
          (let ((data (yeah-turn-handoff-data turn)))
            (should data)
            (should (equal "the survey of the module is done"
                           (plist-get data :summary)))
            (should (equal "write the report of the module"
                           (plist-get data :next_step)))
            (should (equal 2 (plist-get data :depth)))
            (should (equal (format "%s-call-1" "input-parent")
                           (plist-get data :handoff-id))))
          ;; The handoff is not refused by the delivery guard: the tool
          ;; settled successfully though no message text was delivered.
          (let ((end (car (yeah-handoff-test--records session "tool-end"))))
            (should end)
            (should-not (eq (plist-get end :ok) :false))))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-handoff-refuses-work-after-warning ()
  "After the warning of the output budget the only work the run takes
is the work that ends it: another tool is refused, and the refusal
demands `handoff'.  The handoff that follows ends the run as a
transition.  Control: set `yeah-turn-output-warning-fraction' to zero
and no warning is ever given -- the guard never fires and this test
reds with the second probe running.  The checkpoints of the output
budget are off: since wave i338 the kernel settles the handoff itself
at the spent budget, and the warning guard this test holds belongs to
the demand road that stands when they are off."
  (let* ((root (make-temp-file "yeah-handoff-guard-" t))
         (session (yeah-session-open "session-handoff-guard" root))
         (asks 0)
         (turn nil)
         (turn-callback nil)
         (yeah-turn-output-checkpoint-at 0)
         (yeah-perm--rules (list (yeah-perm-rule-make "*" "*" 'allow)))
         ;; ANSWER is the fake model: the continue of a tool call asks
         ;; it again where the result was delivered, the way a provider
         ;; reads the result where it asked for the work.
         (answer nil))
    (unwind-protect
        (let ((yeah-events--vocabulary
               (append yeah-events--vocabulary
                       yeah-handoff-test--vocabulary-entry)))
          (yeah-handoff-test--register-handoff)
          (yeah-handoff-test--register-probe)
          (setq answer
                (lambda ()
                  (setq asks (1+ asks))
                  (cond
                   ;; The first ask: a tool whose result crosses the
                   ;; warning share of a small budget (90 of 100).  The
                   ;; continue asks again where the result lands.
                   ((= asks 1)
                    (funcall turn-callback
                             (list 'tool-call
                                   (list (list :name "probe")
                                         (list)
                                         (lambda (_value)
                                           (run-at-time
                                            0 nil
                                            (lambda () (funcall answer))))))
                             (list :yeah-usage
                                   (list :input 10 :output 90))))
                   ;; The second ask: the model asks for another tool
                   ;; after the warning -- the guard refuses it, and a
                   ;; refusal whose calls carry no continue asks the
                   ;; model again with the demand.
                   ((= asks 2)
                    (funcall turn-callback
                             (list 'tool-call
                                   (list (list :name "probe")
                                         (list)
                                         nil))))
                   ;; The third ask: the handoff ends the run.
                   (t
                    (funcall turn-callback
                             (list 'tool-call
                                   (list (list :name "handoff")
                                         (list "the first probe ran"
                                               "stop"
                                               "nothing is pending"
                                               "none")
                                         nil)))))))
          (setq turn
                (yeah-turn-run
                 session "do the large task"
                 (lambda (_prompt callback)
                   (setq turn-callback callback)
                   (funcall answer))
                 nil 60000 3 nil nil nil nil nil nil nil nil nil 100))
          (yeah-handoff-test--wait turn)
          (should (eq (yeah-turn-state turn) 'handed-off))
          (should (= asks 3))
          ;; The refusal of the second probe is on the record and it
          ;; demands the handoff.
          (let ((refused (cl-find-if
                          (lambda (record)
                            (and (equal "probe" (plist-get record :tool))
                                 (eq (plist-get record :ok) :false)))
                          (yeah-handoff-test--records session "tool-end"))))
            (should refused)
            (should (string-match-p
                     "handoff"
                     (or (plist-get refused :payload) ""))))
          ;; The demand is on the record as a nudge too.
          (should (cl-find-if
                   (lambda (record)
                     (and (equal "nudge" (plist-get record :type))
                          (string-match-p
                           "handoff"
                           (or (plist-get record :payload) ""))))
                   (yeah-handoff-test--records session "nudge")))
          ;; The handoff of the third ask ended the run.
          (should (yeah-handoff-test--records session "handoff")))
      (yeah-tools-unregister "probe")
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-handoff-twice-fails-the-run ()
  "A second handoff of one run is not a transition: the run fails with
the reason instead of writing a second event.  Control: remove the
`handoff-given' check from `yeah-turn--settle-handoff' and this test
reds with a second event on the record."
  (let* ((root (make-temp-file "yeah-handoff-twice-" t))
         (session (yeah-session-open "session-handoff-twice" root))
         (turn (yeah-turn--make :session session :id "t-twice"))
         (args (list "summary" "step" "state" "risk"))
         (calls (list (list (list :name "handoff") args nil)))
         (prepared (list (list :index 0 :name "handoff"
                               :args args :tool-call-id "t-twice-call-1"
                               :request-event-id 1)))
         (results (make-vector 1 (yeah-result-ok "handed"))))
    (unwind-protect
        (let ((yeah-events--vocabulary
               (append yeah-events--vocabulary
                       yeah-handoff-test--vocabulary-entry)))
          ;; The first settle is the transition.
          (yeah-turn--settle-handoff turn nil calls prepared results)
          (should (yeah-turn-handoff-given turn))
          (should (yeah-turn-handoff-data turn))
          ;; The second settle is a fault, not a transition.
          (yeah-turn--settle-handoff turn nil calls prepared results)
          (should (eq (yeah-turn-state turn) 'failed))
          (should (= 1 (length (yeah-handoff-test--records session
                                                           "handoff")))))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-handoff-over-limit-continues-the-run ()
  "A handoff whose call fails -- a field over its limit -- does not
end the run: the model reads the error where it made the call,
corrects the fields, and the second handoff settles.  The live run of
2026-12-15 died on exactly this road before the change.  Control:
restoring the `yeah-turn--fail' in the failed branch of
`yeah-turn--settle-handoff' reds this test with a failed run."
  (let* ((root (make-temp-file "yeah-handoff-retry-" t))
         (session (yeah-session-open "session-handoff-retry" root))
         (asks 0)
         (turn nil)
         (callback nil)
         (yeah-perm--rules (list (yeah-perm-rule-make "*" "*" 'allow))))
    (unwind-protect
        (let ((yeah-events--vocabulary
               (append yeah-events--vocabulary
                       yeah-handoff-test--vocabulary-entry)))
          (yeah-handoff-test--register-handoff)
          (setq answer
                (lambda ()
                  (setq asks (1+ asks))
                  (cond
                   ;; The first ask: a handoff whose next_step is over
                   ;; its limit.  The continue asks again where the
                   ;; error lands, the way a provider reads it.
                   ((= asks 1)
                    (funcall callback
                             (list 'tool-call
                                   (list (list :name "handoff")
                                         (list "the survey of the module is done"
                                               (make-string 1025 ?x)
                                               "the module map: lib/yeah-turn.el owns the loop"
                                               "the report may name a file that moves")
                                         (lambda (_value)
                                           (run-at-time
                                            0 nil
                                            (lambda () (funcall answer))))))))
                   ;; The second ask: the corrected handoff ends the run.
                   (t
                    (funcall callback
                             (list 'tool-call
                                   (list (list :name "handoff")
                                         (list "the survey of the module is done"
                                               "write the report of the module"
                                               "the module map: lib/yeah-turn.el owns the loop"
                                               "the report may name a file that moves")
                                         nil)))))))
          (setq turn
                (yeah-turn-run
                 session "do the large task"
                 (lambda (_prompt cb)
                   (setq callback cb)
                   (funcall answer))
                 nil 60000 3))
          (yeah-handoff-test--wait turn)
          (should (eq (yeah-turn-state turn) 'handed-off))
          (should (= asks 2))
          ;; The failed call is on the record with its error.
          (should (cl-find-if
                   (lambda (record)
                     (and (equal "handoff" (plist-get record :tool))
                          (eq (plist-get record :ok) :false)))
                   (yeah-handoff-test--records session "tool-end")))
          ;; The corrected call settled the transition.
          (should (yeah-handoff-test--records session "handoff"))
          (should (yeah-turn-handoff-data turn)))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-handoff-check-only-continues-the-run ()
  "A handoff whose fields carry check_only true is a dry run, not an
exit: the tool validates the fields, the result travels like the
result of every ordinary tool, and the run continues -- no handoff
event is written and handoff-given stays nil, so the handoff that
follows still settles the transition.  Control: removing the
check_only branch from `yeah-turn--settle-handoff' reds this test --
the run ends at the first ask and the second never comes."
  (let* ((root (make-temp-file "yeah-handoff-check-" t))
         (session (yeah-session-open "session-handoff-check" root))
         (asks 0)
         (turn nil)
         (callback nil)
         (yeah-perm--rules (list (yeah-perm-rule-make "*" "*" 'allow))))
    (unwind-protect
        (let ((yeah-events--vocabulary
               (append yeah-events--vocabulary
                       yeah-handoff-test--vocabulary-entry)))
          (yeah-handoff-test--register-handoff)
          (setq answer
                (lambda ()
                  (setq asks (1+ asks))
                  (cond
                   ;; The first ask: a dry run whose fields pass.  The
                   ;; continue asks again where the answer lands, the
                   ;; way a provider reads it.
                   ((= asks 1)
                    (funcall callback
                             (list 'tool-call
                                   (list (list :name "handoff")
                                         (list "the survey of the module is done"
                                               "write the report of the module"
                                               "the module map: lib/yeah-turn.el owns the loop"
                                               "the report may name a file that moves"
                                               t)
                                         (lambda (_value)
                                           (run-at-time
                                            0 nil
                                            (lambda () (funcall answer))))))))
                   ;; The second ask: the real handoff ends the run.
                   (t
                    (funcall callback
                             (list 'tool-call
                                   (list (list :name "handoff")
                                         (list "the survey of the module is done"
                                               "write the report of the module"
                                               "the module map: lib/yeah-turn.el owns the loop"
                                               "the report may name a file that moves")
                                         nil)))))))
          (setq turn
                (yeah-turn-run
                 session "do the large task"
                 (lambda (_prompt cb)
                   (setq callback cb)
                   (funcall answer))
                 nil 60000 3))
          (yeah-handoff-test--wait turn)
          (should (eq (yeah-turn-state turn) 'handed-off))
          (should (= asks 2))
          ;; The dry run ran as an ordinary tool: ok, with the answer
          ;; of a validation that passed.
          (let ((dry (cl-find-if
                      (lambda (record)
                        (and (equal "handoff" (plist-get record :tool))
                             (eq (plist-get record :ok) t)))
                      (yeah-handoff-test--records session "tool-end"))))
            (should dry)
            (should (equal "the handoff would settle: OK"
                           (plist-get dry :payload))))
          ;; Exactly one handoff event is on the record -- the dry run
          ;; wrote none -- and the transition it settled is the real
          ;; one.
          (should (= 1 (length (yeah-handoff-test--records session
                                                           "handoff"))))
          (should (yeah-turn-handoff-given turn))
          (should (yeah-turn-handoff-data turn)))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-handoff-check-only-over-limit-continues-the-run ()
  "A dry run whose fields break the limits answers with the same
refusal a real handoff would meet -- one error names every cut -- and
the run stays alive: the error travels as the result of the call, no
handoff event is written, and the handoff that follows settles.  This
is the road the defect of the live runs walked: the run learns the
cuts before it spends its exit.  Control: removing the check_only
branch from `yeah-turn--settle-handoff' reds this test -- the failed
dry run would end the run as a failed handoff instead of continuing."
  (let* ((root (make-temp-file "yeah-handoff-check-bad-" t))
         (session (yeah-session-open "session-handoff-check-bad" root))
         (asks 0)
         (turn nil)
         (callback nil)
         (yeah-perm--rules (list (yeah-perm-rule-make "*" "*" 'allow))))
    (unwind-protect
        (let ((yeah-events--vocabulary
               (append yeah-events--vocabulary
                       yeah-handoff-test--vocabulary-entry)))
          (yeah-handoff-test--register-handoff)
          (setq answer
                (lambda ()
                  (setq asks (1+ asks))
                  (cond
                   ;; The first ask: a dry run whose next_step is over
                   ;; its limit.  The continue asks again where the
                   ;; error lands.
                   ((= asks 1)
                    (funcall callback
                             (list 'tool-call
                                   (list (list :name "handoff")
                                         (list "the survey of the module is done"
                                               (make-string 1025 ?x)
                                               "the module map: lib/yeah-turn.el owns the loop"
                                               "the report may name a file that moves"
                                               t)
                                         (lambda (_value)
                                           (run-at-time
                                            0 nil
                                            (lambda () (funcall answer))))))))
                   ;; The second ask: the corrected handoff ends the run.
                   (t
                    (funcall callback
                             (list 'tool-call
                                   (list (list :name "handoff")
                                         (list "the survey of the module is done"
                                               "write the report of the module"
                                               "the module map: lib/yeah-turn.el owns the loop"
                                               "the report may name a file that moves")
                                         nil)))))))
          (setq turn
                (yeah-turn-run
                 session "do the large task"
                 (lambda (_prompt cb)
                   (setq callback cb)
                   (funcall answer))
                 nil 60000 3))
          (yeah-handoff-test--wait turn)
          ;; The run survived the failed dry run and ended as a
          ;; transition on the corrected call.
          (should (eq (yeah-turn-state turn) 'handed-off))
          (should (= asks 2))
          ;; The refusal of the dry run is on the record with the field
          ;; its limit broke.
          (let ((failed (cl-find-if
                         (lambda (record)
                           (and (equal "handoff" (plist-get record :tool))
                                (eq (plist-get record :ok) :false)))
                         (yeah-handoff-test--records session "tool-end"))))
            (should failed)
            (should (string-match-p "next_step"
                                    (or (plist-get failed :payload) ""))))
          ;; Exactly one handoff event is on the record -- the failed
          ;; dry run wrote none -- and the transition settled.
          (should (= 1 (length (yeah-handoff-test--records session
                                                           "handoff"))))
          (should (yeah-turn-handoff-data turn)))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-handoff-anti-loop-escalates-on-repeated-field ()
  "The second and later refusals of the same field escalate: the error
the model reads grows a counter and the demand to restructure, because
the live run of 2026-12-16 trimmed one field fourteen times (1622 down
to 1151) and never crossed the limit.  The fake model here fails three
times and corrects on the fourth -- the bounded, honest shape.  The
counter resets on the settle.  Control: removing the count increment in
`yeah-turn--settle-handoff' reds the escalation should; resetting the
count on failure reds the ordering should."
  (let* ((root (make-temp-file "yeah-handoff-antiloop-" t))
         (session (yeah-session-open "session-handoff-antiloop" root))
         (asks 0)
         (turn nil)
         (callback nil)
         (answer nil)
         (payloads nil)
         (yeah-perm--rules (list (yeah-perm-rule-make "*" "*" 'allow))))
    (unwind-protect
        (let ((yeah-events--vocabulary
               (append yeah-events--vocabulary
                       yeah-handoff-test--vocabulary-entry)))
          (yeah-handoff-test--register-handoff)
          (setq answer
                (lambda ()
                  (setq asks (1+ asks))
                  (cond
                   ((<= asks 3)
                    (funcall callback
                             (list 'tool-call
                                   (list (list :name "handoff")
                                         (list "the survey of the module is done"
                                               (make-string (+ 1100 asks 60) ?x)
                                               "the module map: lib/yeah-turn.el owns the loop"
                                               "the report may name a file that moves")
                                         (lambda (_value)
                                           (run-at-time
                                            0 nil
                                            (lambda () (funcall answer))))))))
                   (t
                    (funcall callback
                             (list 'tool-call
                                   (list (list :name "handoff")
                                         (list "the survey of the module is done"
                                               "write the report of the module"
                                               "the module map: lib/yeah-turn.el owns the loop"
                                               "the report may name a file that moves")
                                         nil)))))))
          (setq turn
                (yeah-turn-run
                 session "do the large task"
                 (lambda (_prompt cb)
                   (setq callback cb)
                   (funcall answer))
                 nil 60000 3))
          (yeah-handoff-test--wait turn)
          (setq payloads
                (mapcar (lambda (r) (or (plist-get r :payload) ""))
                        (cl-remove-if-not
                         (lambda (r)
                           (and (equal "handoff" (plist-get r :tool))
                                (eq (plist-get r :ok) :false)))
                         (yeah-handoff-test--records session "tool-end"))))
          (should (= (length payloads) 3))
          (should-not (string-match-p "failed 2 times" (nth 0 payloads)))
          (should-not (string-match-p "failed 2 times" (nth 1 payloads)))
          (should (string-match-p "failed 2 times" (nth 2 payloads)))
          (should (string-match-p "restructure" (nth 2 payloads)))
          (should (eq (yeah-turn-state turn) 'handed-off))
          (should (= (yeah-turn-handoff-fail-count turn) 0)))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-handoff-tool-rejects-over-limit-fields ()
  "The handoff tool refuses a field over its limit before anything is
written, and one error names every broken field: each entry carries
the field, its actual size, its limit and the cut, so a model that
retries blindly knows how much to cut -- and a run that broke two
fields learns both in one refusal instead of opening them one by one.
Control: remove a limit check from `yeah-handoff-tool' and the
matching form of this test reds; make the message drop the actual
size and the matching `should' on it reds too."
  (cl-macrolet
      ((check-over-limit (call limit actual field &rest context)
         `(should
           (condition-case err
               (progn ,call nil)
             (user-error
              (and (string-match-p ,(format "\\b%d\\b" limit)
                                   (error-message-string err))
                   (string-match-p ,(format "\\b%d\\b" actual)
                                   (error-message-string err))
                   (string-match-p ,field (error-message-string err))
                   ,@(mapcar (lambda (piece) `(string-match-p ,piece
                                                               (error-message-string err)))
                             context)))))))
    (check-over-limit
     (yeah-handoff-tool (make-string 2049 ?x) "step" "state" "risk")
     2048 2049 "summary" "cut 1")
    (check-over-limit
     (yeah-handoff-tool "summary" (make-string 1025 ?x) "state" "risk")
     1024 1025 "next_step" "cut 1")
    (check-over-limit
     (yeah-handoff-tool "summary" "step" "state" (make-string 513 ?x))
     512 513 "remaining_risk" "cut 1"))
  ;; Two broken fields, one error: both entries travel in the text.
  (let ((text (condition-case err
                  (progn (yeah-handoff-tool
                          "summary"
                          (make-string 1729 ?x)
                          (make-string 5201 ?x)
                          "risk")
                         nil)
                (user-error (error-message-string err)))))
    ;; The oversized state does not refuse: the kernel compacts it into
    ;; the pointer (its own check holds that); the next_step still does.
    (should (string-match-p "next_step 1729 > 1024 (cut 705)" text))
    (should-not (string-match-p "state 5201" text)))
  ;; The empty-field refusal is part of the same report: it names the
  ;; field and the contract, not a limit or a size.
  (should (condition-case err
              (progn (yeah-handoff-tool "" "step" "state" "risk") nil)
            (user-error
             (string-match-p "summary: must be a nonempty string"
                             (error-message-string err)))))
  ;; A non-string field lands in the same report too.
  (should (condition-case err
              (progn (yeah-handoff-tool "summary" "step" '(a b) "risk") nil)
            (user-error
             (string-match-p "state: must be a nonempty string"
                             (error-message-string err)))))
  ;; A handoff inside its limits answers and does not signal.
  (should (equal "The run handed its task to the next micro-run."
                 (yeah-result-model-text
                  (yeah-handoff-tool "summary" "step" "state" "risk"))))
  ;; The same fields with check_only true validate and answer the dry
  ;; run: nothing ends, no exit is taken.
  (should (equal "the handoff would settle: OK"
                 (yeah-handoff-tool "summary" "step" "state" "risk" t)))
  ;; The dry run keeps every check of the real handoff: an over-limit
  ;; field still signals, and the report names the field and the cut.
  (should (condition-case err
              (progn (yeah-handoff-tool
                      "summary" (make-string 1025 ?x) "state" "risk" t)
                     nil)
            (user-error
             (and (string-match-p "next_step 1025 > 1024 (cut 1)"
                                  (error-message-string err))
                  (string-match-p "yeah-handoff: "
                                  (error-message-string err)))))))

(ert-deftest yeah-turn-handoff-oversized-state-is-compacted-into-a-pointer ()
  "An oversized state is compacted by the kernel before the refusal:
the full state goes into a file the kernel wrote, and the field the
next micro-run reads becomes the pointer to it -- the handoff settles
instead of spending its nudges on a field no trimming fits.  The live
run of 2026-12-16 16:32 UTC was told to read /tmp/yeah-i129-plan.md
the previous micro-run promised and never wrote; a pointer the kernel
wrote is a pointer that exists.
Control: making `yeah-handoff--dump-state' return a path without the
write reds the existence should; binding the dump directory away reds
the path should."
  (let* ((tmp (make-temp-file "yeah-handoff-dump-" t))
         (state (make-string 5000 ?x))
         (yeah-handoff--dump-directory tmp)
         (compacted (yeah-handoff--compact-state state))
         (pointer (car compacted))
         (path (cdr compacted)))
    (unwind-protect
        (progn
          (should (<= (length pointer) yeah-handoff--state-limit))
          (should (string-match-p (regexp-quote tmp) pointer))
          ;; The handoff with the oversized state settles: the tool
          ;; answers the transition, and the dump file holds the full
          ;; state the pointer names.
          (should (equal "The run handed its task to the next micro-run."
                         (yeah-result-model-text
                          (yeah-handoff-tool "summary" "step" state "risk"))))
          (should (file-exists-p path))
          (with-temp-buffer
            (insert-file-contents path)
            (should (equal (buffer-string) state)))))
      (ignore-errors (delete-directory tmp t))))

(ert-deftest yeah-turn-handoff-identical-retry-is-refused-with-the-road ()
  "A handoff call that repeats the previous failed call byte for byte
is refused with the road named: the same arguments cannot settle
twice -- the live run of 2026-12-15 spent twelve identical attempts on
one field (state=5023 three times, 4235 three times, 4150 three
times).  Control: removing the equality check from `yeah-handoff-tool'
reds the byte-for-byte should; unbinding the dynamic never reds the
plain size refusal instead."
  (let* ((tmp (make-temp-file "yeah-handoff-retry-" t))
         (next_step (make-string 1200 ?x))
         (args (list "summary" next_step "state" "risk")))
    (unwind-protect
        (progn
          ;; The first attempt fails on the size and the kernel dumps
          ;; the state; the dynamic carries the failed args.
          (let ((first (condition-case err
                           (progn (let ((yeah-handoff--dump-directory tmp))
                                    (apply #'yeah-handoff-tool args))
                                  nil)
                         (user-error (error-message-string err)))))
            (should (string-match-p "next_step 1200 > 1024" first)))
          (let ((yeah-turn--handoff-last-args-dyn args)
                (yeah-handoff--dump-directory tmp))
            (let ((second (condition-case err
                              (progn (apply #'yeah-handoff-tool args) nil)
                            (user-error (error-message-string err)))))
              (should (string-match-p "byte for byte" second))
              (should (string-match-p "yeah-handoff: " second))))
          ;; Different arguments hear the ordinary refusal, not the
          ;; byte-for-byte word.
          (let ((yeah-turn--handoff-last-args-dyn args)
                (yeah-handoff--dump-directory tmp))
            (let ((changed (condition-case err
                               (progn (yeah-handoff-tool "summary" (make-string 1100 ?y)
                                                         "state"
                                                         "risk")
                                      nil)
                             (user-error (error-message-string err)))))
              (should (string-match-p "next_step 1100 > 1024" changed))
              (should-not (string-match-p "byte for byte" changed)))))
      (ignore-errors (delete-directory tmp t)))))

;;; test-yeah-turn-handoff.el ends here

(ert-deftest yeah-turn-handoff-settles-the-normalized-next-step ()
  "A handoff that compacts its next step at the spent budget settles.
The live session of 2026-12-30 (session-2-f9a4a8) succeeded at the tool
and died at the write: the tool compacted the field, the writer read the
raw arguments, and the journal refused them.  The writer now reads the
fields the tool normalized, and the event carries the compacted next
step.  Control: make `yeah-turn--settle-handoff' read the raw arguments
again and this test reds with the journal error.  The checkpoints of
the output budget are off: since wave i338 the kernel settles its own
handoff at the spent budget, and the model-authored handoff this test
holds rides the demand road that stands when they are off."
  (let* ((root (make-temp-file "yeah-handoff-normalized-" t))
         (session (yeah-session-open "session-handoff-normalized" root))
         (asks 0)
         (turn nil)
         (turn-callback nil)
         (yeah-turn-output-checkpoint-at 0)
         (yeah-perm--rules (list (yeah-perm-rule-make "*" "*" 'allow)))
         (next (make-string 1100 ?n))
         (answer nil))
    (unwind-protect
        (let ((yeah-events--vocabulary
               (append yeah-events--vocabulary
                       yeah-handoff-test--vocabulary-entry)))
          (yeah-handoff-test--register-handoff)
          (yeah-handoff-test--register-probe)
          (setq answer
                (lambda ()
                  (setq asks (1+ asks))
                  (cond
                   ((= asks 1)
                    (funcall turn-callback
                             (list 'tool-call
                                   (list (list :name "probe") (list) nil))
                             (list :yeah-usage (list :input 10 :output 90))))
                   (t
                    (funcall turn-callback
                             (list 'tool-call
                                   (list (list :name "handoff")
                                         (list "the survey is done"
                                               next
                                               "the map"
                                               "none")
                                         nil)))))))
          (setq turn
                (yeah-turn-run
                 session "do the large task"
                 (lambda (_prompt callback)
                   (setq turn-callback callback)
                   (funcall answer))
                 nil 60000 3 nil nil nil nil nil nil nil nil nil 100))
          (yeah-handoff-test--wait turn)
          (should (eq (yeah-turn-state turn) 'handed-off))
          (let* ((event (car (yeah-handoff-test--records session "handoff")))
                 (next-step (plist-get event :next_step)))
            (should event)
            (should (<= (length next-step) 1024))
            (should (string-match-p "was saved by the kernel" next-step)))
          (should-not
           (cl-find-if
            (lambda (record)
              (and (equal "error" (plist-get record :type))
                   (string-match-p "yeah-events"
                                   (plist-get record :payload))))
            (yeah-handoff-test--records session "error"))))
      (ignore-errors (delete-directory root t)))))
