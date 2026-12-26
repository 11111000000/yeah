;;; yeah-control.el --- queued human control of agent runs -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; A controller owns one session's active turn and persistent pending FIFO.
;; Inputs carry frozen configuration captured at submission.  Steering is
;; consumed only at tool-batch boundaries.  Loading pending work never starts
;; a model request; recovery is always explicit.
;;
;; The pending queue is written into the journal as it changes: an input that
;; enters the queue, starts a run, is recovered or is withdrawn is named in
;; the log by its id.  The editor's view of the queue is therefore a
;; projection of the records and not a second, invisible state.
;;
;; A run that ends `handed-off' continues itself: the controller queues
;; the next micro-run of the chain as an ordinary ask, with the frozen
;; chain metadata the queue already persists.  The chain is bounded, a
;; withdrawn continuation stops it, and a service restart loses
;; nothing -- the continuation is in the queue, and the queue is a
;; file (wave i119).

;;; Code:

(require 'cl-lib)
(require 'yeah-turn)
(require 'yeah-events)
(require 'yeah-input)
(require 'yeah-session)
(require 'yeah-tools)

(cl-defstruct (yeah-control (:constructor yeah-control--make))
  "Runtime control state for one session."
  session
  transport
  answerer
  budget
  max-nudges
  frozen-defaults
  tools
  active-turn
  task-prompt
  completion-listeners
  ;; GUIDANCE-FN answers the text the runs of this session give the
  ;; model with their first prompt: the rules of the mode as it is now.
  ;; A function and not a string, because the mode changes mid-session,
  ;; and the rules a run hears must be the rules it lives under.
  guidance-fn)

(defcustom yeah-control-default-deadline-seconds 0
  "Whole-run timeout of the runs a controller starts, in seconds.
A run that hangs -- a provider that never answers, a tool that waits
for ever -- holds the queue of the person behind it, and the attached
placement has no ACP client to bound it.  The live report of
2026-12-10, from Igor Bykov: a resumed run visibly did nothing for
fifty minutes, because nothing ended it and nothing said why.  A value
of zero gives no run a deadline; the deadline of a frozen input still
wins over this default."
  :type 'integer
  :group 'yeah-control)

(defcustom yeah-control-default-max-micro-runs 4
  "How many micro-runs one chain of handoffs may hold.
The first run of a chain is depth zero, and a continuation the limit
refuses is never enqueued: the person decides what happens next.  The
default of four is the default the plan of wave i119 proposed
\(`docs/AGENT-MICRO-RUNS-PLAN.md', section 9); it is an owner decision
and this variable is where the owner changes it."
  :type 'natnum
  :group 'yeah-control)

(defun yeah-control--continuation-frozen (input handoff)
  "Return the frozen plist of the micro-run that continues INPUT.
HANDOFF is the settled handoff plist the ended run carried.  The
original prompt travels in the frozen data, so a continuation of a
continuation always carries the task the person asked, not the one
the last handoff named.  Return nil when the chain limit refuses the
continuation: a chain the limit stops is not enqueued, and the person
decides what happens next.  Control: remove the limit check and the
limit test of the unit suite reds with a continuation at the limit."
  (let* ((frozen (plist-get input :frozen))
         (depth (or (plist-get frozen :micro-run-depth) 0))
         (next (1+ depth)))
    (when (< next yeah-control-default-max-micro-runs)
      (list :micro-run-depth next
            :parent-input-id (plist-get input :id)
            :handoff-id (plist-get handoff :handoff-id)
            :original-prompt
            (or (plist-get frozen :original-prompt)
                (plist-get input :prompt))))))

(defun yeah-control--continuation-prompt (original-prompt handoff depth)
  "Return the prompt of the micro-run DEPTH that continues the task.
ORIGINAL-PROMPT is the task the person asked, and HANDOFF carries what
the previous micro-run did and left.  The prompt holds the original
task verbatim: a continuation answers the question of the person, not
the summary of the last handoff.  A prompt of the last depth of the
chain also says the run is the last one, so it never reports
`completed' with the work half covered.  Control: losing the original
prompt in the builder reds the unit test that matches it verbatim;
dropping the last-run honesty paragraph reds the test that demands it
at the last depth only."
  (format
   (concat
    "Continue the task the person asked.  This is micro-run %d of a \
bounded chain of micro-runs.\n\nThe task:\n%s\n\nWhat the previous \
micro-run did:\n%s\n\nThe state it left:\n%s\n\nThe next step, \
exactly:\n%s\n\nWork on the task.  When it is done, end the run with \
`finish' and a report.  If the remaining output budget cannot hold \
the work, call `handoff' with an exact next step and a compact \
state; the limits are summary <= 2048, next_step <= 1024, \
state <= 4096, remaining_risk <= 512 characters, all four nonempty \
strings -- to fit the state, restructure it (dump the bulk to a file \
and pass the path), do not trim word by word."
    (when (= depth (1- yeah-control-default-max-micro-runs))
      "\n\nYou are the LAST micro-run of the chain (%d of %d).  The \
chain ends with you: if the work will not fit your budget, call \
`handoff' -- the person continues it -- or end with an honest answer \
that names exactly what remains undone.  Do not report the task \
complete while any part of it is not done."))
   depth
   original-prompt
   (plist-get handoff :summary)
   (plist-get handoff :state)
   (plist-get handoff :next_step)
   depth
   yeah-control-default-max-micro-runs))

(defun yeah-control--supersede-continuations (control &optional keep-id)
  "Withdraw from CONTROL the queued continuations but KEEP-ID.
A queued continuation is a pending input whose frozen data carries a
micro-run depth.  A newer handoff supersedes the older one: the FIFO
would start the stale state of the past first (the phone run of
2026-12-26 14:49 started from the handoff of 14:41 and re-did the
steps the 14:48 run had already done)."
  (dolist (pending (yeah-control-pending control))
    (when (and (plist-get (plist-get pending :frozen) :micro-run-depth)
               (not (equal (plist-get pending :id) keep-id)))
      (yeah-control-withdraw control (plist-get pending :id)))))

(defun yeah-control--task-for-continuation (control asked)
  "Return the task a continuation of CONTROL names for ASKED.
A nudge of the person («?») is a real ask but a poor task name: the
continuation names the last substantive ask of the session -- an ask
of at least twelve characters that is not itself a continuation --
and falls back to ASKED when nothing substantive was asked."
  (if (and asked (>= (length asked) 12))
      asked
    (or (yeah-control-task-prompt control) asked)))

(defun yeah-control--queue-continuation (control input turn)
  "Queue the continuation of the run of CONTROL that handed off.
INPUT is the input the handing-off run started from, and TURN is that
run.  The continuation is an ordinary ask in the persistent FIFO, and
it is enqueued BEFORE the next ask is started: the start finds it in
the queue, and a run the person never waited for does not sit idle
\(wave i119).  At the chain limit nothing is enqueued.  A withdrawn
continuation never runs, so the chain stops -- the withdraw path of
the queue is the cancel of the chain.  Control: skipping the enqueue
when the depth is past zero reds the controller test of the unit
suite; enqueueing after the next ask starts reds the ordering test,
which asserts the continuation runs."
  (when (and (yeah-turn-done turn)
             (eq (yeah-turn-state turn) 'handed-off)
             (yeah-turn-handoff-data turn))
    (let* ((handoff (yeah-turn-handoff-data turn))
           (frozen (yeah-control--continuation-frozen input handoff)))
      (when frozen
        (yeah-control--supersede-continuations control)
        (let ((task (yeah-control--task-for-continuation
                     control (plist-get frozen :original-prompt))))
          (setq frozen (plist-put frozen :original-prompt task))
          (yeah-control-submit
           control
           (yeah-control--continuation-prompt
            task
            handoff
            (plist-get frozen :micro-run-depth))
           frozen nil 'no-auto-start))))))

(defconst yeah-control--terminal-words
  '("turn-end" "cancel" "finish" "error" "unfinished"
    "service-exit" "session-orphaned" "turn-orphaned")
  "The record words after which a journal needs no orphan word.
A journal whose last record names none of these ended in the middle
of work.")

(defun yeah-control--settle-dead-run (session)
  "Name the dead run SESSION's journal may be carrying.
A control is a new owner of the journal.  A journal whose last record
is not terminal and that went quiet for `yeah-session-orphan-age'
belongs to a run that died: the same word the service's sweep writes
lands here, so the projection settles the run and the questions it
left behind, and the mode line never reads a waiting run nobody is
running.  A session without a file, a fresh session and a journal
that carries its verdict are left alone.  Return SESSION."
  (when-let* ((path (plist-get session :path))
              ((file-exists-p path))
              (records (plist-get session :records))
              ((consp records))
              (last (car (last records)))
              (type (plist-get last :type))
              ((not (member type yeah-control--terminal-words)))
              (quiet-for (- (float-time)
                            (float-time
                             (file-attribute-modification-time
                              (file-attributes path)))))
              ((> quiet-for yeah-session-orphan-age)))
    (yeah-events-write session "session-orphaned"
                       :last-type type
                       :last-ts (plist-get last :timestamp)
                       :reason "the run that wrote this journal died without a terminal record; the control that opened it marks it dead"))
  session)

(defun yeah-control-new (session &optional transport answerer budget max-nudges frozen tools guidance-fn)
  "Return a controller for SESSION without starting any work.
TRANSPORT, ANSWERER, BUDGET and MAX-NUDGES are frozen for subsequent inputs.
FROZEN is additional serializable configuration recorded with each input.
TOOLS are the tools of the session that the shared registry does not
hold: the tools of the MCP servers the client named.  They belong to
the runs of this session and to no other run.  GUIDANCE-FN answers the
text the runs of the session give the model with their first prompt;
the control calls it at every start, so the text names the mode that
holds now."
  (yeah-control--settle-dead-run session)
  (yeah-control--make
   :session session
   :transport (or transport
                  (and (fboundp 'yeah-gptel-request) #'yeah-gptel-request))
   :answerer (or answerer #'yeah-approval-policy-decision)
   :budget (or budget yeah-context-default-budget)
   :max-nudges (or max-nudges yeah-turn-default-max-nudges)
   :frozen-defaults frozen
   :tools tools
   :task-prompt nil
   :completion-listeners (make-hash-table :test 'equal)
   :guidance-fn guidance-fn))

(defun yeah-control--registry (control)
  "Return the registry snapshot of a run of CONTROL, or nil.
The tools of the session are the tools of the registry of its runs: a
session that named MCP servers has their tools, and the model sees them
among the others.  The snapshot is a copy of the shared registry, so
the tools of this session do not leak into the runs of the other
sessions."
  (let ((tools (yeah-control-tools control)))
    (when tools
      (let ((snapshot (yeah-tools-snapshot)))
        (yeah-tools-with-registry snapshot
          (dolist (spec tools)
            (unless (yeah-tools-get (plist-get spec :name))
              (yeah-tools-register spec))))
        snapshot))))

(defun yeah-control--frozen (control kind prompt frozen)
  "Build a new KIND input for PROMPT with FROZEN configuration in CONTROL."
  (list :kind kind
        :prompt prompt
        :frozen (append (list :budget (yeah-control-budget control)
                              :max-nudges (yeah-control-max-nudges control)
                              :submitted-at (time-to-seconds))
                        (yeah-control-frozen-defaults control)
                        frozen)))

(defun yeah-control--steering-batch (control)
  "Pop all currently queued steering inputs from CONTROL.
Ordinary asks retain their FIFO positions.

The batch itself writes nothing into the journal: the caller says what
happened to the inputs — delivered to a run, or withdrawn with it."
  (let ((inputs nil))
    (dolist (input (yeah-input-pending (yeah-control-session control)))
      (when (eq 'steering (plist-get input :kind))
        (let ((taken (yeah-input-withdraw (yeah-control-session control)
                                          (plist-get input :id))))
          (when taken
            (push taken inputs)))))
    (nreverse inputs)))

(defun yeah-control--deliver-steering (control)
  "Return the steering of CONTROL that a running turn may take now.
The inputs leave the queue because a run takes them: the journal says
`input-taken' for each of them."
  (mapc (lambda (input) (yeah-control--write-taken control input))
        (yeah-control--steering-batch control)))

(defun yeah-control--journal-kind (input)
  "Return the journal's string form of the kind of INPUT."
  (format "%s" (or (plist-get input :kind) 'ask)))

(defun yeah-control--write-queued (control input)
  "Write the `input-queued' event of INPUT into the journal of CONTROL.
The frozen configuration of the input belongs to the event.  A frozen
configuration the journal cannot represent is left out of it: the queue
event still tells the truth about the queue, and the run it belongs to
must not stop because of it."
  (let* ((session (yeah-control-session control))
         (fields (list :input_id (plist-get input :id)
                       :input_kind (yeah-control--journal-kind input)
                       :prompt (plist-get input :prompt)))
         (frozen (plist-get input :frozen)))
    (if frozen
        (condition-case nil
            (apply #'yeah-events-write session "input-queued"
                   (append fields (list :frozen frozen)))
          (error
           (apply #'yeah-events-write session "input-queued" fields)))
      (apply #'yeah-events-write session "input-queued" fields))))

(defun yeah-control--write-taken (control input &optional recovered)
  "Write the `input-taken' event of INPUT into the journal of CONTROL.
A RECOVERED input was started explicitly by the person, after a restart
or a cancellation: the journal then says `input-recovered'."
  (yeah-events-write (yeah-control-session control)
                     (if recovered "input-recovered" "input-taken")
                     :input_id (plist-get input :id)
                     :input_kind (yeah-control--journal-kind input)))

(defun yeah-control--write-withdrawn (control input reason)
  "Write the `input-withdrawn' event of INPUT into the journal of CONTROL.
REASON says why the input left the queue.  The id of the input is part of
the event: a withdrawn input must leave the pending list of the editor."
  (yeah-events-write (yeah-control-session control) "input-withdrawn"
                     :input_id (plist-get input :id)
                     :kind (yeah-control--journal-kind input)
                     :reason reason))

(defun yeah-control--release-steering (control)
  "Withdraw from CONTROL the steering the ended run never delivered.
A steering is addressed to one run.  When that run is over, the
steering is not handed to the next one: it is withdrawn, and the
withdrawal is written into the journal, so that the person can see
that their words were not used."
  (dolist (input (yeah-control--steering-batch control))
    (yeah-control--write-withdrawn
     control input "the run it was addressed to ended"))
  nil)

(defun yeah-control-add-completion-listener (control input-id callback)
  "Register runtime CALLBACK for INPUT-ID in CONTROL.
The callback is memory-only and is never included in frozen input data.
Multiple listeners run in registration order and are removed before running."
  (unless (and (stringp input-id) (not (string-empty-p input-id)))
    (signal 'user-error (list "yeah-control: INPUT-ID must be a nonempty string")))
  (unless (functionp callback)
    (signal 'user-error (list "yeah-control: CALLBACK must be a function")))
  (let ((listeners (or (yeah-control-completion-listeners control)
                       (setf (yeah-control-completion-listeners control)
                             (make-hash-table :test 'equal)))))
    (puthash input-id
             (append (gethash input-id listeners) (list callback))
             listeners))
  callback)

(defun yeah-control--notify-completion (control input &optional turn state)
  "Notify and remove, in CONTROL, the listeners of INPUT with TURN and STATE."
  (let* ((input-id (plist-get input :id))
         (listeners (yeah-control-completion-listeners control))
         (callbacks (and listeners (gethash input-id listeners)))
         (completion (list :input-id input-id :input input :turn turn
                           :state (or state (and turn (yeah-turn-state turn))))))
    (when listeners
      (remhash input-id listeners))
    (dolist (callback callbacks)
      (condition-case err
          (funcall callback completion)
        (error
         (message "yeah-control completion listener failed: %s"
                  (error-message-string err)))))
    completion))

(defun yeah-control--start-next (control &optional recovered)
  "Start the oldest pending ask in CONTROL when no turn is active.
A steering is not a task: it belongs to a run, and it is delivered at
a tool-batch boundary, never started on its own.
When RECOVERED is non-nil, the input was started explicitly by the
person and the journal says `input-recovered' instead of `input-taken'.
Return the active turn or nil when the queue holds no ask."
  (let ((active (yeah-control-active-turn control)))
    (when (and active (not (yeah-turn-done active)))
      (user-error "yeah-control: a turn is already active"))
    (let ((input (yeah-input-take (yeah-control-session control) 'ask)))
      (when input
        (yeah-control--write-taken control input recovered)
        (let ((turn
               (yeah-turn-run
                (yeah-control-session control)
                (plist-get input :prompt)
                (yeah-control-transport control)
                (yeah-control-answerer control)
                (or (plist-get (plist-get input :frozen) :budget)
                    (yeah-control-budget control))
                (or (plist-get (plist-get input :frozen) :max-nudges)
                    (yeah-control-max-nudges control))
                (lambda (finished)
                  (setf (yeah-control-active-turn control) nil)
                  (yeah-control--release-steering control)
                  (yeah-control--queue-continuation control input finished)
                  (yeah-control--notify-completion control input finished)
                  (yeah-control--start-next control))
                (lambda (_turn)
                  (yeah-control--deliver-steering control))
                input
                (or (plist-get (plist-get input :frozen) :deadline-seconds)
                    (and (> yeah-control-default-deadline-seconds 0)
                         yeah-control-default-deadline-seconds))
                (yeah-control--registry control)
                nil nil nil
                (let* ((fn (yeah-control-guidance-fn control))
                       (text (when fn (funcall fn))))
                  text))))
          (unless (yeah-turn-done turn)
            (setf (yeah-control-active-turn control) turn))
          turn)))))

(defun yeah-control-submit (control prompt &optional frozen on-complete no-auto-start)
  "Queue PROMPT with FROZEN data in CONTROL, and return its persistent id.
ON-COMPLETE receives one plist of shape
`:input-id ID :input INPUT :turn TURN-OR-NIL :state STATE'.  It is runtime
state only, never serialized with INPUT.  A queued input has its own completion
notification, and withdrawing it reports state `cancelled' with a nil turn.
NO-AUTO-START enqueues the input without starting it: the caller starts
the work itself, exactly once, where the ordering is its own to own --
the continuation of a handed-off run is queued this way, before the
callback's final `yeah-control--start-next' starts it (the live session
of 2026-12-16 caught the double start: submit's auto-start raced the
callback's start and the settle of the handed-off run recorded a
phantom error).  Control: let submit auto-start a continuation again
and the race test of the handoff suite reds with the phantom error."
  (let ((input (yeah-input-enqueue
                (yeah-control-session control)
                (yeah-control--frozen control 'ask prompt frozen))))
    ;; A top-level ask of substance is the task a continuation names:
    ;; a nudge of the person («?») is a real ask but a poor task name,
    ;; so the memory keeps the last ask that carried twelve characters
    ;; or more and was not itself a continuation.
    (when (and (null (plist-get frozen :micro-run-depth))
               (>= (length prompt) 12))
      (setf (yeah-control-task-prompt control) prompt))
    (yeah-control--write-queued control input)
    (when on-complete
      (yeah-control-add-completion-listener control (plist-get input :id)
                                            on-complete))
    (unless (or no-auto-start (yeah-control-active-turn control))
      (yeah-control--start-next control))
    (plist-get input :id)))

(defun yeah-control-ask (control prompt &optional frozen)
  "Queue PROMPT as an ordinary ask with FROZEN configuration.
Retain the original return value: CONTROL's active turn, or nil when all work
finished synchronously.  Use `yeah-control-submit' to obtain the input id."
  (yeah-control-submit control prompt frozen)
  (yeah-control-active-turn control))

(defun yeah-control-steer (control prompt &optional frozen)
  "Queue the PROMPT of a clarification in CONTROL, or an ask when idle.
Steering is delivered after the current tool batch, never between tools."
  (let ((active (yeah-control-active-turn control)))
    (if (and active (not (yeah-turn-done active)))
        (let ((input (yeah-input-enqueue
                      (yeah-control-session control)
                      (yeah-control--frozen control 'steering prompt frozen))))
          (yeah-control--write-queued control input)
          input)
      (yeah-control-ask control prompt frozen)))
  (yeah-control-active-turn control))

(defun yeah-control-cancel (control &optional reason)
  "Cancel the active turn of CONTROL with REASON, leaving pending inputs."
  (when-let* ((active (yeah-control-active-turn control)))
    (yeah-turn-cancel active reason)))

(defun yeah-control-recover-next (control)
  "Explicitly start in CONTROL the oldest pending input after a restart.
The journal says `input-recovered': the input was started by the person,
not by the automatic continuation of a run."
  (yeah-control--start-next control t))

(defun yeah-control-pending (control)
  "Return CONTROL's pending inputs without executing them."
  (yeah-input-pending (yeah-control-session control)))

(defun yeah-control-withdraw (control id)
  "Withdraw from CONTROL the pending input ID and complete its listeners.
The journal records the withdrawal with the id of the input: the pending
list of the editor is a projection of the journal, and a withdrawn input
must leave it."
  (when-let* ((input (yeah-input-withdraw (yeah-control-session control) id)))
    (yeah-control--write-withdrawn control input "withdrawn by the person")
    (yeah-control--notify-completion control input nil 'cancelled)
    input))

(defun yeah-control-done-p (control)
  "Return non-nil when CONTROL has no active turn."
  (null (yeah-control-active-turn control)))

(provide 'yeah-control)
;;; yeah-control.el ends here
