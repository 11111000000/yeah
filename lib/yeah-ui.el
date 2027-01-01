;;; yeah-ui.el --- a pure projection of the session journal -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; `yeah-ui-view' is a one-pass, side-effect-free projection of journal
;; records.  It does not read files, create buffers, choose faces or depend on
;; the execution kernel.  Stable envelope ids correlate tool calls, approvals
;; and child work.  Records from older journals use a deliberately conservative
;; positional fallback: only a unique candidate is correlated; ambiguity is
;; represented as unknown rather than guessed.

;;; Code:

(require 'cl-lib)

;; `read-eval' is special: the reader of an old record binds it to nil
;; so that `#.' never runs, and a binding of a lexical file is no
;; binding of a special variable unless the file says so.
(defvar read-eval)

(cl-defstruct (yeah-ui--projection (:constructor yeah-ui--make-projection))
  session
  capabilities
  blocks
  calls
  approvals
  inputs
  (calls-by-id (make-hash-table :test 'equal))
  (calls-by-request (make-hash-table :test 'equal))
  (legacy-calls (make-hash-table :test 'equal))
  (approvals-by-tool (make-hash-table :test 'equal))
  (approvals-by-request (make-hash-table :test 'equal))
  (legacy-approvals (make-hash-table :test 'equal))
  (inputs-by-id (make-hash-table :test 'equal))
  (children (make-hash-table :test 'equal))
  current-activity
  current-activity-key
  (activity-children (make-hash-table :test 'eq))
  usage-input
  usage-output
  usage-reported-p
  (estimated 0)
  (state 'idle)
  error)

;;;; Blocks of the projection

(defun yeah-ui--value (record &rest keys)
  "Return the value of the first of KEYS present in RECORD."
  (cl-loop for key in keys
           when (plist-member record key)
           return (plist-get record key)))

(defun yeah-ui--event-key (record index)
  "Return a deterministic key for RECORD at zero-based INDEX."
  (or (plist-get record :id) (format "record-%d" index)))

(defun yeah-ui--event-block-id (record index)
  "Return the stable block id for RECORD at zero-based INDEX."
  (format "event:%s" (yeah-ui--event-key record index)))

(defun yeah-ui--block (record _index kind id &rest fields)
  "Build a block of KIND with ID from RECORD and append FIELDS."
  (append
   (list :kind kind
         :id id
         :event-id (plist-get record :id)
         :timestamp (plist-get record :timestamp)
         :run-id (yeah-ui--value record :run_id :run-id)
         :turn-id (yeah-ui--value record :turn_id :turn-id)
         :parent-event-id (yeah-ui--value record :parent_event_id
                                          :parent-event-id))
   fields))

(defun yeah-ui--add-block (projection block)
  "Add BLOCK to PROJECTION and return it."
  (push block (yeah-ui--projection-blocks projection))
  block)

(defun yeah-ui--generic (projection record index &optional reason)
  "Add an explicit generic block for RECORD at INDEX with optional REASON.
PROJECTION is the projection the block joins."
  (yeah-ui--add-block
   projection
   (yeah-ui--block record index :event (yeah-ui--event-block-id record index)
                   :event-type (plist-get record :type)
                   :record record
                   :text (if reason
                             (format "%s event (%s)"
                                     (or (plist-get record :type) "unknown")
                                     reason)
                           (format "%s event"
                                   (or (plist-get record :type) "unknown")))
                   :fallback-reason reason)))

(defun yeah-ui--bookkeeping-text (record)
  "Return the quiet one-line summary of a bookkeeping RECORD."
  (let ((type (plist-get record :type)))
    (pcase type
      ;; A continuation of a chain of micro-runs is named for what it
      ;; is: the person sees the automatic continuation, the queue
      ;; hides nothing (wave i119).
      ("input-queued"
       (let ((kind (plist-get record :kind))
             (prompt (plist-get record :prompt)))
         (if (plist-get (plist-get record :frozen) :micro-run-depth)
           (format "micro-run %s queued"
                   (plist-get (plist-get record :frozen) :micro-run-depth))
           (if (and kind (not (equal kind "ask")) prompt)
               (format "%s queued: %s"
                       kind
                       (truncate-string-to-width
                        (replace-regexp-in-string "[\n\r]+" " " prompt)
                        60 nil nil "…"))
             "prompt queued"))))
      ("input-taken"
       (let ((kind (plist-get record :kind))
             (prompt (plist-get record :prompt)))
         (if (and kind (not (equal kind "ask")) prompt)
             (format "%s taken: %s"
                     kind
                     (truncate-string-to-width
                      (replace-regexp-in-string "[\n\r]+" " " prompt)
                      60 nil nil "…"))
           "prompt taken")))
      ("permission-auto"
       (format "%s %s · allowed without a question"
               (or (plist-get record :action) "tool")
               (or (plist-get record :resource) "")))
      ("request-started" "model request started")
      ("input-recovered" "prompt recovered")
      ("turn-start" "turn started")
      ("turn-end"
       (if (equal "handed-off" (plist-get record :state))
           "turn handed off to the next micro-run"
         (format "turn %s" (or (plist-get record :state) "ended"))))
      ("service-exit"
       (format "the service stopped (%s)"
               (or (plist-get record :reason) "no reason given")))
      ("session-orphaned"
       (format "the run died mid-run (%s); the sweep marked the journal orphaned"
               (or (plist-get record :last-type) "unknown")))
      ("turn-orphaned"
       (format "turn %s was open when its run died"
               (or (plist-get record :turn_id) "unknown")))
      ("main-thread-stall"
       (let ((ms (plist-get record :duration_ms)))
         (if (numberp ms)
             (format "main thread stalled %.1f s" (/ ms 1000.0))
           "main thread stalled")))
      ("usage-summary"
       (format "%s in / %s out total%s"
               (or (plist-get record :input) "?")
               (or (plist-get record :output) "?")
               (if (plist-get record :model)
                   (format " · %s" (plist-get record :model))
                 "")))
      ("todo"
       (let ((items (append (plist-get record :items) nil)))
         (if items
             (format "todo: %d of %d done"
                     (cl-count-if
                      (lambda (item)
                        (member (plist-get item :status) '("done" :done)))
                      items)
                     (length items))
           "todo list updated")))
      (_ (format "%s event" type)))))

(defun yeah-ui--bookkeeping (projection record index)
  "Add a quiet bookkeeping block for RECORD at INDEX to PROJECTION.
Bookkeeping is the machinery of a run: its boundaries, its token use and
its todo list.  The block carries a one-line summary and never the raw
record, so no renderer downstream can print Lisp at the person."
  (yeah-ui--add-block
   projection
   (yeah-ui--block record index :bookkeeping
                   (yeah-ui--event-block-id record index)
                   :event-type (plist-get record :type)
                   :text (yeah-ui--bookkeeping-text record))))

(defun yeah-ui--true-p (value)
  "Return non-nil when journal VALUE represents true."
  (and value (not (memq value '(:false :json-false)))))

(defun yeah-ui--allowed-p (effect)
  "Return non-nil when permission EFFECT allow execution."
  (or (eq effect 'allow) (eq effect :allow) (equal effect "allow")))

(defun yeah-ui--normalize-args (record)
  "Return normalized arguments carried by RECORD.
New records carry their normalized value directly.  Older records printed the
argument list; read that printed representation without read-time evaluation,
and retain the original string when it is not one complete readable value."
  (let ((args (yeah-ui--value record :arguments :args)))
    (if (not (stringp args))
        args
      (condition-case nil
          (let* ((read-eval nil)
                 (parsed (read-from-string args))
                 (rest (substring args (cdr parsed))))
            (if (string-match-p "\\`[ \t\n\r\f]*\\'" rest)
                (car parsed)
              args))
        (error args)))))

(defun yeah-ui--close-activity (projection)
  "End the current contiguous tool activity in PROJECTION."
  (setf (yeah-ui--projection-current-activity projection) nil
        (yeah-ui--projection-current-activity-key projection) nil))

(defun yeah-ui--activity-continues-p (projection)
  "Return non-nil when the next activity continues across an auto grant.
An auto grant is a quiet bookkeeping line between two calls of the same
activity: the calls stay one activity on the screen, and the grant line
stands beside the call it answers instead of collecting after every
tool of the run."
  (let ((blocks (yeah-ui--projection-blocks projection)))
    (and blocks
         (eq (plist-get (car blocks) :kind) :bookkeeping)
         (equal (plist-get (car blocks) :event-type) "permission-auto")
         (let ((prior (cdr blocks)))
           (while (and prior
                       (eq (plist-get (car prior) :kind) :approval))
             (setq prior (cdr prior)))
           (and prior
                (eq (plist-get (car prior) :kind) :activity)
                t)))))

(defun yeah-ui--start-activity (projection record index &optional explicit)
  "Start and add an activity for RECORD at INDEX.
PROJECTION is the projection the activity belongs to.
EXPLICIT is the activity id supplied by a real activity event, if any."
  (let* ((key (or (yeah-ui--value record :turn_id :turn-id)
                  (yeah-ui--value record :run_id :run-id)
                  'session))
         (continued
          (and (not explicit) (yeah-ui--activity-continues-p projection)))
         (activity
          (append
           (yeah-ui--block
            record index :activity
            (or explicit (format "activity:%s" (yeah-ui--event-key record index)))
            :text (plist-get record :payload)
            :state 'running
            :children nil)
           (when continued (list :continued t)))))
    (yeah-ui--add-block projection activity)
    (setf (yeah-ui--projection-current-activity projection) activity
          (yeah-ui--projection-current-activity-key projection) key)
    activity))

(defun yeah-ui--activity-for (projection record index)
  "Return the activity of PROJECTION that owns a tool RECORD at INDEX."
  (let ((key (or (yeah-ui--value record :turn_id :turn-id)
                 (yeah-ui--value record :run_id :run-id)
                 'session)))
    (unless (and (yeah-ui--projection-current-activity projection)
                 (equal key (yeah-ui--projection-current-activity-key projection)))
      (yeah-ui--start-activity projection record index))
    (yeah-ui--projection-current-activity projection)))

;;;; Tool calls

(defun yeah-ui--start-call (projection record index request-p stable-p)
  "Create a tool block from RECORD at INDEX into PROJECTION.
REQUEST-P says whether this is a request rather than an unmatched end.
STABLE-P says whether the record has a stable tool call id."
  (let* ((activity (yeah-ui--activity-for projection record index))
         (name (plist-get record :tool))
         (call-id (if stable-p
                      (yeah-ui--value record :tool_call_id :tool-call-id)
                    (format "legacy-tool:%s" (yeah-ui--event-key record index))))
         (request-id (if request-p
                         (plist-get record :id)
                       (yeah-ui--value record :request_event_id :request-event-id)))
         (call (yeah-ui--block
                record index :tool call-id
                :tool name
                :name name
                :args (and request-p (yeah-ui--normalize-args record))
                :state 'running
                :ok nil
                :result nil
                :duration-ms nil
                :exit-code nil
                :artifacts nil
                :truncated nil
                :metadata nil
                :request-id request-id
                :tool-call-id (and stable-p call-id)
                :activity-id (plist-get activity :id)
                :correlation (if stable-p 'by-id 'legacy))))
    (push call (gethash activity (yeah-ui--projection-activity-children projection)))
    (push call (yeah-ui--projection-calls projection))
    (when (and request-p stable-p)
      (puthash call-id call (yeah-ui--projection-calls-by-id projection)))
    (when (and request-p request-id)
      (puthash request-id call (yeah-ui--projection-calls-by-request projection)))
    (when (and request-p (not stable-p))
      (push call (gethash name (yeah-ui--projection-legacy-calls projection))))
    (setf (yeah-ui--projection-state projection) 'running)
    call))

(defun yeah-ui--mark-ambiguous-calls (projection name record index)
  "Mark same-name legacy requests ambiguous and preserve RECORD as a generic event.
PROJECTION and NAME select the ambiguous candidates; INDEX locates RECORD."
  (let ((calls (gethash name (yeah-ui--projection-legacy-calls projection))))
    (dolist (call calls)
      (setf (plist-get call :state) 'unknown
            (plist-get call :correlation) 'ambiguous))
    (remhash name (yeah-ui--projection-legacy-calls projection))
    (yeah-ui--generic projection record index 'ambiguous-tool-correlation)))

(defun yeah-ui--finish-call (call record)
  "Update tool CALL from its correlated terminal RECORD."
  (let* ((ok (yeah-ui--true-p (plist-get record :ok)))
         (refused (eq (plist-get call :state) 'refused))
         (raw-result (yeah-ui--value record :payload :result))
         ;; A refusal of the kernel that argues with the model ("The
         ;; call was refused: ... the summary is not the road ...") is
         ;; road guidance, not a report for the person: a failed tool
         ;; shows its first lines here, and the full text stays in the
         ;; journal of the session (the walk of 2026-12-18 printed a
         ;; whole paragraph of model guidance into the Activity).
         (result (if (and (stringp raw-result)
                          (not ok)
                          (> (length raw-result) 240))
                     (concat (substring raw-result 0 240)
                             "… — the full text is in the journal of the session")
                   raw-result))
         (duration (yeah-ui--value record :duration_ms :duration-ms))
         (exit-code (yeah-ui--value record :exit_code :exit-code))
         (nested (and (listp result) result)))
    (setf (plist-get call :event-id) (plist-get record :id)
          (plist-get call :result) result
          (plist-get call :duration-ms) duration
          (plist-get call :exit-code) exit-code
          (plist-get call :artifacts)
          (or (plist-get record :artifacts)
              (and nested (plist-get nested :artifacts)))
          (plist-get call :truncated)
          (or (plist-get record :truncated)
              (and nested (plist-get nested :truncated)))
          (plist-get call :metadata)
          (or (plist-get record :metadata)
              (and nested (plist-get nested :metadata)))
          (plist-get call :ok) (and ok (not refused) t)
          (plist-get call :state) (cond (refused 'refused)
                                        (ok 'done)
                                        (t 'failed)))))

(defun yeah-ui--end-call (projection record index)
  "Correlate one tool-end RECORD at INDEX in PROJECTION."
  (let* ((call-id (yeah-ui--value record :tool_call_id :tool-call-id))
         (request-id (yeah-ui--value record :request_event_id :request-event-id))
         (name (plist-get record :tool))
         (call (cond
                (call-id (gethash call-id (yeah-ui--projection-calls-by-id projection)))
                (request-id
                 (gethash request-id (yeah-ui--projection-calls-by-request projection)))
                (t nil))))
    (cond
     (call
      (unless call-id
        (remhash name (yeah-ui--projection-legacy-calls projection)))
      (yeah-ui--finish-call call record))
     (call-id
      (yeah-ui--finish-call
       (yeah-ui--start-call projection record index nil t) record))
     (request-id
      (yeah-ui--generic projection record index 'unmatched-tool-end))
     (t
      (let ((candidates (gethash name (yeah-ui--projection-legacy-calls projection))))
        (cond
         ((= (length candidates) 1)
          (remhash name (yeah-ui--projection-legacy-calls projection))
          (yeah-ui--finish-call (car candidates) record))
         ((> (length candidates) 1)
          (yeah-ui--mark-ambiguous-calls projection name record index))
         (t
          (yeah-ui--generic projection record index 'unmatched-tool-end))))))))

;;;; Approvals

(defun yeah-ui--approval-key (record)
  "Return the legacy correlation key of an approval RECORD."
  (list (plist-get record :action) (plist-get record :resource)))

(defun yeah-ui--forget-approval (projection approval)
  "Remove APPROVAL from the pending correlation indexes of PROJECTION."
  (let ((tool-id (plist-get approval :tool-call-id))
        (request-id (plist-get approval :request-id))
        (key (plist-get approval :legacy-key)))
    (when tool-id
      (puthash tool-id
               (delq approval
                     (gethash tool-id (yeah-ui--projection-approvals-by-tool projection)))
               (yeah-ui--projection-approvals-by-tool projection)))
    (when request-id
      (remhash request-id (yeah-ui--projection-approvals-by-request projection)))
    (puthash key
             (delq approval
                   (gethash key (yeah-ui--projection-legacy-approvals projection)))
             (yeah-ui--projection-legacy-approvals projection))))

(defconst yeah-ui--owed-states '(pending deferred)
  "The approval states of a question the person still owes.
A word that ends the run turns every such question into an abandoned
one: the run that would have carried the answer is gone.")

(defun yeah-ui--abandon-approvals (projection record reason)
  "Turn every question still owed in PROJECTION into an abandoned one.
RECORD is the word that ended the run; REASON names why the question
left the queue.  The block stays in the journal as the record of a
question nobody answered; the queue forgets it, so the mode line does
not read a waiting run that is over."
  (dolist (approval (yeah-ui--projection-approvals projection))
    (when (memq (plist-get approval :state) yeah-ui--owed-states)
      (yeah-ui--forget-approval projection approval)
      ;; plist-put writes in place, a key the block holds or a new one:
      ;; a setf of an absent key writes the expanded rebinding into the
      ;; loop variable, and the journal never sees it.
      (plist-put approval :state 'abandoned)
      (plist-put approval :reason reason)
      (plist-put approval :event-id (plist-get record :id))
      ;; The call the question was about never ran: its answer went
      ;; with the run that died, and the journal must not show it as
      ;; still waiting.
      (when-let* ((tool-id (plist-get approval :tool-call-id))
                  (call (gethash tool-id
                                 (yeah-ui--projection-calls-by-id projection)))
                  ((eq (plist-get call :state) 'awaiting-approval)))
        (setf (plist-get call :state) 'refused
              (plist-get call :ok) nil)))))

(defun yeah-ui--settle-run (projection record reason state)
  "Settle the run of PROJECTION at the end-of-run RECORD.
A run that still reads as working (running or awaiting-approval) and
never named its own verdict takes STATE -- the honest word for a run
that ended without one -- and the questions it still owed become
abandoned with REASON, and the tools it started but never heard back
from become unknown -- no result is assigned by guessing.  A verdict
the run already named is kept."
  (when (memq (yeah-ui--projection-state projection) '(running awaiting-approval))
    (setf (yeah-ui--projection-state projection) state))
  (yeah-ui--abandon-approvals projection record reason)
  (dolist (call (yeah-ui--projection-calls projection))
    (when (eq (plist-get call :state) 'running)
      (setf (plist-get call :state) 'unknown))))

(defun yeah-ui--request-approval (projection record index)
  "Project one permission-request RECORD at INDEX into PROJECTION."
  (let* ((tool-id (yeah-ui--value record :tool_call_id :tool-call-id))
         (id (yeah-ui--event-block-id record index))
         (key (yeah-ui--approval-key record))
         (approval
          (yeah-ui--block
           record index :approval id
           :action (plist-get record :action)
           :resource (plist-get record :resource)
           :arguments (yeah-ui--normalize-args record)
           :state 'pending
           :effect nil
           :request-id (plist-get record :id)
           :decision-id nil
           :defer-event-id nil
           :deferred-request-id nil
           :reason nil
           :tool-call-id tool-id
           :legacy-key key
           :correlation (if tool-id 'by-id 'legacy))))
    (yeah-ui--add-block projection approval)
    (push approval (yeah-ui--projection-approvals projection))
    (when tool-id
      (push approval
            (gethash tool-id (yeah-ui--projection-approvals-by-tool projection)))
      (when-let* ((call (gethash tool-id (yeah-ui--projection-calls-by-id projection))))
        (when (eq (plist-get call :state) 'running)
          (setf (plist-get call :state) 'awaiting-approval))))
    (unless tool-id
      (let ((calls (gethash (plist-get record :action)
                            (yeah-ui--projection-legacy-calls projection))))
        (when (and (= (length calls) 1)
                   (eq (plist-get (car calls) :state) 'running))
          (setf (plist-get (car calls) :state) 'awaiting-approval))))
    (when (plist-get record :id)
      (puthash (plist-get record :id) approval
               (yeah-ui--projection-approvals-by-request projection)))
    (push approval
          (gethash key (yeah-ui--projection-legacy-approvals projection)))
    (setf (yeah-ui--projection-state projection) 'awaiting-approval)
    approval))

(defun yeah-ui--decision-candidates (projection record)
  "Return the pending approval candidates of PROJECTION for RECORD."
  (let* ((tool-id (yeah-ui--value record :tool_call_id :tool-call-id))
         (parent-id (yeah-ui--value record :parent_event_id :parent-event-id))
         (request-id (yeah-ui--value record :request_event_id :request-event-id))
         (by-tool (and tool-id
                       (gethash tool-id (yeah-ui--projection-approvals-by-tool projection))))
         (by-request
          (or (and request-id
                   (when-let* ((approval
                               (gethash request-id
                                        (yeah-ui--projection-approvals-by-request projection))))
                     (list approval)))
              (and parent-id
                   (when-let* ((approval
                               (gethash parent-id
                                        (yeah-ui--projection-approvals-by-request projection))))
                     (list approval))))))
    (or by-tool by-request
        (gethash (yeah-ui--approval-key record)
                 (yeah-ui--projection-legacy-approvals projection)))))

(defun yeah-ui--decide-approval (projection record index)
  "Project one permission-decision RECORD at INDEX into PROJECTION.
A defer marker keeps the approval pending; only a final allow or deny resolves
it.  The deferred wire request id is metadata, not a second tool correlation
key."
  (let ((candidates (yeah-ui--decision-candidates projection record))
        (effect (plist-get record :effect))
        (deferred (let ((value (plist-get record :effect)))
                    (or (memq value '(defer :defer)) (equal value "defer")))))
    (cond
     ((= (length candidates) 1)
      (let* ((approval (car candidates))
             (allowed (yeah-ui--allowed-p effect))
             (tool-id (plist-get approval :tool-call-id))
             (call (or (and tool-id
                            (gethash tool-id
                                     (yeah-ui--projection-calls-by-id projection)))
                       (let ((calls (gethash (plist-get record :action)
                                             (yeah-ui--projection-legacy-calls projection))))
                         (and (= (length calls) 1) (car calls))))))
        (if deferred
            (progn
              (setf (plist-get approval :state) 'deferred
                    (plist-get approval :effect) effect
                    (plist-get approval :defer-event-id) (plist-get record :id)
                    (plist-get approval :deferred-request-id)
                    (yeah-ui--value record :deferred_request_id
                                    :deferred-request-id :request_id :defer)
                    (plist-get approval :event-id) (plist-get record :id))
              (when (and call (eq (plist-get call :state) 'running))
                (setf (plist-get call :state) 'awaiting-approval))
              (setf (yeah-ui--projection-state projection) 'awaiting-approval))
          (yeah-ui--forget-approval projection approval)
          (setf (plist-get approval :state) (if allowed 'approved 'refused)
                (plist-get approval :effect) effect
                (plist-get approval :decision-id) (plist-get record :id)
                (plist-get approval :event-id) (plist-get record :id))
          (when call
            (cond
             ((not allowed)
              (setf (plist-get call :state) 'refused
                    (plist-get call :ok) nil))
             ((eq (plist-get call :state) 'awaiting-approval)
              (setf (plist-get call :state) 'running))))
          (setf (yeah-ui--projection-state projection) 'running))))
     ((> (length candidates) 1)
      (dolist (approval candidates)
        (yeah-ui--forget-approval projection approval)
        (setf (plist-get approval :state) 'unknown
              (plist-get approval :correlation) 'ambiguous)
        (when-let* ((call (and (plist-get approval :tool-call-id)
                              (gethash (plist-get approval :tool-call-id)
                                       (yeah-ui--projection-calls-by-id projection)))))
          (setf (plist-get call :state) 'unknown
                (plist-get call :correlation) 'ambiguous)))
      (let ((calls (gethash (plist-get record :action)
                            (yeah-ui--projection-legacy-calls projection))))
        (dolist (call calls)
          (setf (plist-get call :state) 'unknown
                (plist-get call :correlation) 'ambiguous))
        (when calls
          (remhash (plist-get record :action)
                   (yeah-ui--projection-legacy-calls projection))))
      (setf (yeah-ui--projection-state projection) 'unknown)
      (yeah-ui--generic projection record index 'ambiguous-permission-correlation))
     (t
      (yeah-ui--generic projection record index 'unmatched-permission-decision)))))

(defun yeah-ui--auto-settle (projection record)
  "Settle the question that a permission-auto RECORD answers in PROJECTION.
The asynchronous road writes the permission-request before it asks the
answerer (wave i116), and an answer that comes at once with no question
is journaled as one permission-auto record instead of a decision (wave
i50): the request must not stay owed forever, or the mode line reads a
waiting run that nobody waits on -- the phone walk of 2026-12-29 carried
twenty such questions for twenty auto-allowed calls.  The auto record
names the tool_call_id of the call it allows; the one matching question
still owed becomes approved, the call runs again, and the run is
working.  With no matching question the record is pure bookkeeping and
nothing is settled; an ambiguous match is left owed rather than guessed."
  (let* ((tool-id (yeah-ui--value record :tool_call_id :tool-call-id))
         (candidates
          (cl-remove-if-not
           (lambda (approval)
             (memq (plist-get approval :state) yeah-ui--owed-states))
           (or (and tool-id
                    (gethash tool-id
                             (yeah-ui--projection-approvals-by-tool projection)))
               (gethash (yeah-ui--approval-key record)
                        (yeah-ui--projection-legacy-approvals projection))))))
    (when (= (length candidates) 1)
      (let* ((approval (car candidates))
             (call (and tool-id
                        (gethash tool-id
                                 (yeah-ui--projection-calls-by-id projection)))))
        (yeah-ui--forget-approval projection approval)
        (plist-put approval :state 'approved)
        (plist-put approval :effect "allow")
        ;; :auto marks a grant nobody was asked about: the chat view
        ;; hides it as machinery, the journal view keeps it.
        (plist-put approval :auto t)
        (plist-put approval :decision-id (plist-get record :id))
        (plist-put approval :event-id (plist-get record :id))
        (when (and call (eq (plist-get call :state) 'awaiting-approval))
          (setf (plist-get call :state) 'running))
        (setf (yeah-ui--projection-state projection) 'running)))))

;;;; Children and inputs

(defun yeah-ui--spawn (projection record index)
  "Project one spawn RECORD at INDEX into PROJECTION."
  (let* ((child (plist-get record :child))
         (spawn-id (plist-get record :id))
         (spawn (yeah-ui--block
                 record index :spawn (yeah-ui--event-block-id record index)
                 :child child
                 :role (plist-get record :role)
                 :depth (plist-get record :depth)
                 :state 'running
                 :spawn-id spawn-id
                 :child-end-id nil
                 :summary nil
                 :lineage-id child
                 :correlation 'by-child-id)))
    (yeah-ui--add-block projection spawn)
    (push spawn (gethash child (yeah-ui--projection-children projection)))
    (yeah-ui--close-activity projection)
    (setf (yeah-ui--projection-state projection) 'running)
    spawn))

(defun yeah-ui--child-end (projection record index)
  "Project one child-end RECORD at INDEX into PROJECTION, with its spawn."
  (let* ((child (plist-get record :child))
         (candidates (gethash child (yeah-ui--projection-children projection)))
         (ok (yeah-ui--true-p (plist-get record :ok)))
         (spawn (and (= (length candidates) 1) (car candidates)))
         (block
          (yeah-ui--block
           record index :child-end (yeah-ui--event-block-id record index)
           :child child
           :role (plist-get record :role)
           :ok (and ok t)
           :summary (plist-get record :summary)
           :state (if spawn (if ok 'done 'failed) 'unknown)
           :spawn-id (and spawn (plist-get spawn :spawn-id))
           :lineage-id child
           :correlation (cond (spawn 'by-child-id)
                              (candidates 'ambiguous)
                              (t 'unmatched)))))
    (cond
     (spawn
      (remhash child (yeah-ui--projection-children projection))
      (setf (plist-get spawn :state) (if ok 'done 'failed)
            (plist-get spawn :child-end-id) (plist-get record :id)
            (plist-get spawn :summary) (plist-get record :summary))
      (unless (plist-get block :parent-event-id)
        (setf (plist-get block :parent-event-id) (plist-get spawn :spawn-id))))
     (candidates
      (dolist (candidate candidates)
        (setf (plist-get candidate :state) 'unknown
              (plist-get candidate :correlation) 'ambiguous))
      (remhash child (yeah-ui--projection-children projection))))
    (yeah-ui--add-block projection block)
    (yeah-ui--close-activity projection)
    block))

(defun yeah-ui--input (record)
  "Return the pending input represented by RECORD."
  (let ((nested (plist-get record :input)))
    (if (and (plist-member record :input) (listp nested))
        (copy-tree nested)
      (list :id (yeah-ui--value record :input_id :input-id)
            :kind (yeah-ui--value record :input_kind :input-kind :kind)
            :prompt (yeah-ui--value record :prompt :payload)
            :frozen (plist-get record :frozen)
            :created-at (or (yeah-ui--value record :created_at :created-at)
                            (plist-get record :timestamp))))))

(defun yeah-ui--queue-input (projection record)
  "Add the pending input of RECORD to PROJECTION."
  (let* ((input (yeah-ui--input record))
         (id (plist-get input :id)))
    (when (and id (not (gethash id (yeah-ui--projection-inputs-by-id projection))))
      (puthash id input (yeah-ui--projection-inputs-by-id projection))
      (push input (yeah-ui--projection-inputs projection)))))

(defun yeah-ui--dequeue-input (projection record)
  "Remove the explicitly identified pending input of RECORD from PROJECTION."
  (when-let* ((id (yeah-ui--value record :input_id :input-id)))
    (remhash id (yeah-ui--projection-inputs-by-id projection))))

;;;; Simple events and the projection

(defun yeah-ui--message (projection record index kind role)
  "Add a message block of KIND and ROLE for RECORD at INDEX into PROJECTION."
  (let ((text (plist-get record :payload)))
    (yeah-ui--add-block
     projection
     (yeah-ui--block record index kind (yeah-ui--event-block-id record index)
                     :role role
                     :text text))
    (when (and (eq kind :user)
               (not (plist-get (yeah-ui--projection-session projection) :title)))
      (setf (plist-get (yeah-ui--projection-session projection) :title)
            (yeah-ui--short-title text)))
    (yeah-ui--close-activity projection)
    (setf (yeah-ui--projection-state projection)
          (if (eq kind :assistant) 'completed 'running))
    (when (eq kind :user)
      (setf (yeah-ui--projection-error projection) nil))))

(defun yeah-ui--short-title (text)
  "Return the first line of TEXT as a session title.
A session's name is a line, not a whole prompt: the first line of
the person's words, trimmed, at most sixty columns."
  (let* ((string (format "%s" (or text "")))
         (first (if (string-match "\\`\\([^\n]*\\)" string)
                    (match-string 1 string)
                  string)))
    (truncate-string-to-width (string-trim first) 60 nil nil "…")))

(defun yeah-ui--simple-event (projection record index kind fields state)
  "Add a block of KIND with FIELDS for RECORD at INDEX into PROJECTION.
It also sets STATE."
  (yeah-ui--add-block
   projection
   (apply #'yeah-ui--block record index kind
          (yeah-ui--event-block-id record index) fields))
  (yeah-ui--close-activity projection)
  (when state
    (setf (yeah-ui--projection-state projection) state)))

(defun yeah-ui--header (projection record)
  "Apply session metadata from the header RECORD to PROJECTION."
  (let ((session (yeah-ui--projection-session projection)))
    (dolist (entry '((:id :session_id :session-id)
                     (:title :title)
                     (:project :project :project_root :project-root)
                     (:placement :placement)
                     (:profile :profile)
                     (:model :model)))
      (when-let* ((value (apply #'yeah-ui--value record (cdr entry))))
        (setf (plist-get session (car entry)) value)))
    (when (plist-member record :capabilities)
      (setf (yeah-ui--projection-capabilities projection)
            (plist-get record :capabilities)))))

(defun yeah-ui--handle (projection record index)
  "Fold one RECORD at INDEX into PROJECTION."
  (let ((type (plist-get record :type)))
    (unless (equal type "usage")
      (setf (yeah-ui--projection-estimated projection)
            (+ (yeah-ui--projection-estimated projection)
               (max 1 (ceiling (/ (length (format "%S" record)) 4.0))))))
    (unless (plist-get (yeah-ui--projection-session projection) :id)
      (when-let* ((id (yeah-ui--value record :session_id :session-id)))
        (setf (plist-get (yeah-ui--projection-session projection) :id) id)))
    (pcase type
      ("header" (yeah-ui--header projection record))
      ("session-model"
       ;; The model of a session is its state, and the journal names it:
       ;; a session that changed its model shows the model it runs on.
       (setf (plist-get (yeah-ui--projection-session projection) :model)
             (plist-get record :model)))
      ("user-message" (yeah-ui--message projection record index :user "user"))
      ("assistant-message"
       (yeah-ui--message projection record index :assistant "assistant"))
      ("reasoning"
       (yeah-ui--simple-event projection record index :reasoning
                              (list :text (or (plist-get record :payload)
                                              (plist-get record :text)))
                              'running))
      ("activity"
       (yeah-ui--start-activity
        projection record index
        (or (yeah-ui--value record :activity_id :activity-id)
            (yeah-ui--event-block-id record index)))
       (setf (yeah-ui--projection-state projection) 'running))
      ("tool-request" (yeah-ui--start-call projection record index t
                                           (and (yeah-ui--value record :tool_call_id
                                                                     :tool-call-id)
                                                t)))
      ("tool-end" (yeah-ui--end-call projection record index)
       (setf (yeah-ui--projection-state projection) 'running))
      ("tool-dropped"
       ;; The model said the same thing twice and the tool runs once.  The
       ;; drop is visible in the journal, and it does not close the activity
       ;; of the call that is still running.
       (yeah-ui--generic projection record index))
      ("permission-request" (yeah-ui--request-approval projection record index))
      ("permission-decision" (yeah-ui--decide-approval projection record index))
      ("compaction"
       (yeah-ui--simple-event
        projection record index :compaction
        (list :cut-point (yeah-ui--value record :cut_point :cut-point)
              :summary (plist-get record :summary)
              :text (plist-get record :summary))
        'running))
      ("pruning"
       (yeah-ui--simple-event projection record index :pruning
                              (list :keep-chars (plist-get record :keep-chars))
                              'running))
      ("steering"
       (yeah-ui--simple-event projection record index :steering
                              (list :text (plist-get record :payload)
                                    :payload (plist-get record :payload))
                              'running))
      ("nudge"
       (yeah-ui--simple-event projection record index :nudge
                              (list :text (plist-get record :payload)
                                    :payload (plist-get record :payload))
                              'running))
      ("retry"
       ;; The provider dropped the request and it is asked again: the person
       ;; must see that the run went on and why it asked again.
       (yeah-ui--simple-event projection record index :retry
                              (list :text (plist-get record :payload)
                                    :payload (plist-get record :payload))
                              'running))
      ("unfinished"
       ;; A supervised run that spent its nudge budget without the model
       ;; finishing: the person must see that the work is not done.
       (yeah-ui--simple-event projection record index :unfinished
                              (list :text (plist-get record :payload)
                                    :payload (plist-get record :payload)
                                    :reason (plist-get record :reason))
                              'unfinished)
       (yeah-ui--abandon-approvals projection record
                                   "the run ended unfinished before the question was answered"))
      ("cancel"
       (yeah-ui--simple-event projection record index :cancel
                              (list :text (plist-get record :payload)
                                    :payload (plist-get record :payload))
                              'cancelled)
       (yeah-ui--abandon-approvals projection record
                                   "the run was cancelled before the question was answered"))
      ("finish"
       (yeah-ui--simple-event projection record index :finish
                              (list :summary (plist-get record :summary)
                                    :answer (plist-get record :answer)
                                    :text (or (plist-get record :answer)
                                              (plist-get record :summary)))
                              'completed)
       (yeah-ui--abandon-approvals projection record
                                   "the run finished without answering the question"))
      ("error"
       (let ((reason (plist-get record :payload)))
         (yeah-ui--simple-event projection record index :error
                                (list :error reason :text reason)
                                'failed)
         (setf (yeah-ui--projection-error projection) reason))
       (yeah-ui--abandon-approvals projection record
                                   "the run failed before the question was answered"))
      ("spawn" (yeah-ui--spawn projection record index))
      ("child-end" (yeah-ui--child-end projection record index))
      ("permission-auto"
       ;; The auto record answers the request the async road already
       ;; wrote, so the question does not stay owed forever.
       (yeah-ui--auto-settle projection record)
       (yeah-ui--bookkeeping projection record index)
       ;; The grant belongs beside the call it answers.  Ending the
       ;; activity here keeps the quiet line in its place in the stream;
       ;; the next call continues the same activity without a second
       ;; Activity heading.
       (yeah-ui--close-activity projection))
      ("request-started"
       ;; The boundary of a model request is machinery, not conversation:
       ;; a quiet bookkeeping line the chat toggle governs, not a generic
       ;; event name piled on every request (the phone walk of 2026-12-29).
       (yeah-ui--bookkeeping projection record index)
       (yeah-ui--close-activity projection))
      ("permission-revoke"
       ;; A revoke is a decision of the person about the standing
       ;; policy, not conversation: the journal keeps the record, the
       ;; ledger is the surface that shows it, and the mode line
       ;; counts what still stands.
       (yeah-ui--bookkeeping projection record index))
      ("input-queued"
       (yeah-ui--queue-input projection record)
       (yeah-ui--bookkeeping projection record index)
       (yeah-ui--close-activity projection))
      ("main-thread-stall"
       ;; The stall is health telemetry, not conversation: the journal
       ;; and the debrief keep the number, and the chat view carries
       ;; one dimmed line instead of a growing pile of event names
       ;; (the phone walk of 2026-12-23).
       (yeah-ui--bookkeeping projection record index))
      ((or "input-taken" "input-recovered")
       (yeah-ui--dequeue-input projection record)
       (yeah-ui--bookkeeping projection record index)
       (yeah-ui--close-activity projection))
      ("turn-start"
       (yeah-ui--bookkeeping projection record index)
       (yeah-ui--close-activity projection))
      ("turn-end"
       (yeah-ui--bookkeeping projection record index)
       (yeah-ui--close-activity projection)
       (if (equal "handed-off" (plist-get record :state))
           ;; The run continues in the next micro-run: nothing is over,
           ;; and a question the run carries stays owed.
           (setf (yeah-ui--projection-state projection) 'running)
         ;; A turn that ends settles the run: a journal that stops here
         ;; was a run that ended without a closing word, and the next
         ;; reader must not meet it as a run still working.
         (yeah-ui--settle-run projection record
                              "the turn ended without answering the question"
                              'completed)))
      ("service-exit"
       ;; The service named its exit: a run the exit interrupts is
       ;; dead, and the reader must not meet it as alive.
       (yeah-ui--bookkeeping projection record index)
       (yeah-ui--close-activity projection)
       (yeah-ui--settle-run projection record
                            "the service ended while the run was working"
                            'unfinished))
      ((or "session-orphaned" "turn-orphaned")
       ;; The sweep of the orphans says a run of this journal died: the
       ;; word the sweep wrote settles the run it names.
       (yeah-ui--bookkeeping projection record index)
       (yeah-ui--close-activity projection)
       (yeah-ui--settle-run projection record
                            "the run died and the sweep named it orphaned"
                            'unfinished))
      ("usage-summary"
       (yeah-ui--bookkeeping projection record index)
       (yeah-ui--close-activity projection))
      ("todo"
       (yeah-ui--bookkeeping projection record index)
       (yeah-ui--close-activity projection))
      ("input-withdrawn"
       (yeah-ui--dequeue-input projection record)
       (yeah-ui--simple-event
        projection record index :input-withdrawn
        (list :input-id (yeah-ui--value record :input_id :input-id)
              :input-kind (plist-get record :kind)
              :reason (plist-get record :reason))
        nil))
      ("usage"
       (let ((input (plist-get record :input))
             (output (plist-get record :output)))
         (when (numberp input)
           (setf (yeah-ui--projection-usage-input projection)
                 (+ (or (yeah-ui--projection-usage-input projection) 0) input)
                 (yeah-ui--projection-usage-reported-p projection) t))
         (when (numberp output)
           (setf (yeah-ui--projection-usage-output projection)
                 (+ (or (yeah-ui--projection-usage-output projection) 0) output)
                 (yeah-ui--projection-usage-reported-p projection) t))))
      (_
       (yeah-ui--generic projection record index)
       (yeah-ui--close-activity projection)))))

(defun yeah-ui--finalize (projection)
  "Return the view plist of PROJECTION without consuming its accumulation.
The accumulation lists are kept in push order on the projection so an
incremental reader can keep handling new records into the same object;
finalization therefore reverses copies (`reverse', not `nreverse') and
sets the children and state of each activity block idempotently.  A pure
one-pass call and an incremental call share this one finalization."
  (let* ((blocks (reverse (yeah-ui--projection-blocks projection)))
         (calls (reverse (yeah-ui--projection-calls projection)))
         (approvals (reverse (yeah-ui--projection-approvals projection)))
         (inputs (reverse (yeah-ui--projection-inputs projection)))
         (pending-approvals
          (cl-remove-if-not (lambda (approval)
                              (memq (plist-get approval :state)
                                    '(pending deferred)))
                            approvals))
         (pending-inputs
          (cl-remove-if-not
           (lambda (input)
             (gethash (plist-get input :id)
                      (yeah-ui--projection-inputs-by-id projection)))
           inputs))
         (active-count
          (cl-count-if (lambda (call)
                         (eq (plist-get call :state) 'running))
                       calls))
         (state (yeah-ui--projection-state projection))
         (status-state
          (cond ((memq state '(completed cancelled failed)) state)
                (pending-approvals 'awaiting-approval)
                ((> active-count 0) 'running)
                (t state)))
         (usage (list :input (yeah-ui--projection-usage-input projection)
                      :output (yeah-ui--projection-usage-output projection)
                      :reported-p (and (yeah-ui--projection-usage-reported-p
                                        projection)
                                       t)
                      :estimated (yeah-ui--projection-estimated projection))))
    (dolist (block blocks)
      (when (eq (plist-get block :kind) :activity)
        (let ((children
               (reverse
                (gethash block (yeah-ui--projection-activity-children projection)))))
          (setf (plist-get block :children) children
                (plist-get block :state)
                (cond
                 ((cl-some (lambda (call)
                             (memq (plist-get call :state)
                                   '(running awaiting-approval)))
                           children)
                  'running)
                 ((cl-some (lambda (call)
                             (eq (plist-get call :state) 'unknown))
                           children)
                  'unknown)
                 (t 'done))))))
    (list :session (yeah-ui--projection-session projection)
          :status (list :state status-state
                        :active-tool-count active-count
                        :pending-approval-count (length pending-approvals)
                        :error (yeah-ui--projection-error projection))
          :blocks blocks
          :pending-approvals pending-approvals
          :pending-inputs pending-inputs
          :usage usage
          :capabilities (yeah-ui--projection-capabilities projection)
          :transcript (cl-remove-if-not
                       (lambda (block)
                         (memq (plist-get block :kind) '(:user :assistant)))
                       blocks)
          :calls calls
          :pending pending-approvals)))

(defun yeah-ui--fresh-projection ()
  "Return an empty projection with the session envelope initialised."
  (yeah-ui--make-projection
   :session (list :id nil :title nil :project nil :placement nil
                  :profile nil :model nil)))

(defun yeah-ui-view (records)
  "Return a pure, deterministic view of journal RECORDS.

The new view has this shape:

  (:session (:id ID :title TITLE :project ROOT :placement PLACEMENT
            :profile PROFILE :model MODEL)
   :status (:state STATE :active-tool-count N :error ERROR)
   :blocks (BLOCK ...)
   :pending-approvals (APPROVAL ...)
   :pending-inputs (INPUT ...)
   :usage (:input N-OR-NIL :output N-OR-NIL
           :reported-p BOOL :estimated N)
   :capabilities CAPS)

Every block has :kind, stable :id, :event-id, :timestamp, :run-id, :turn-id
and :parent-event-id.  Message blocks also have :role and :text.  Tool blocks
are children of :activity blocks and have :id (the tool_call_id when present),
:tool/:name, normalized :args, :state, :ok, :result, :artifacts, :truncated,
:metadata, :request-id and :tool-call-id.  Their states are running,
awaiting-approval, done, failed, refused or unknown.  Approval blocks carry
:action, :resource, :arguments, :request-id, :decision-id, :effect and :state;
their states are pending, deferred, approved, refused, abandoned or unknown.
A deferred approval also has :defer-event-id and the wire's
:deferred-request-id, and stays in :pending-approvals until a final decision.
An abandoned approval also has :reason naming the word that ended its run: a
run that was cancelled, failed or died without answering leaves its question
in the journal, out of the queue.
An activity continued after a permission-auto bookkeeping line carries
:continued t: its calls render under the preceding Activity heading, so the
grant stays between the calls it separates instead of collecting after the
whole activity.  Compaction,
pruning, steering, nudge, retry, cancel, finish, error, spawn, child-end and
input-withdrawn have their own kinds.  Unknown or uncorrelatable records become
explicit :event blocks carrying the original :record and, when applicable,
:fallback-reason.

The bookkeeping of a run -- input-queued, input-taken, input-recovered,
turn-start, turn-end, usage-summary and todo -- becomes :bookkeeping blocks
that carry a one-line :text summary and the :event-type, never the raw record.
An :event block also carries a quiet :text line, so a renderer can name an
unknown event without printing its plist.

Stable tool_call_id correlation is used whenever available.  Without metadata,
only a unique tool name or action/resource candidate is matched.  Multiple
candidates are all marked unknown and the terminal record remains visible as
an :event; no result is assigned by guessing.  Spawn and child-end blocks are
linked by :spawn-id/:child-end-id and :lineage-id.

Provider usage is accumulated independently for input and output.  A missing
side stays nil; :reported-p is nil when no numeric provider value exists.
:estimated is a separate record-text heuristic, never a substitute for reported
usage and never a dollar cost.

For compatibility, :transcript contains the same user/assistant block objects,
:calls the same tool block objects and :pending the same pending approval
objects as the new fields.  These aliases do not introduce another truth."
  (let ((projection (yeah-ui--fresh-projection)))
    (cl-loop for record in records
             for index from 0
             do (yeah-ui--handle projection record index))
    (yeah-ui--finalize projection)))

(defun yeah-ui-view-cached (records cache)
  "Return the view of RECORDS, reusing CACHE across append-only growth.
CACHE is a hash table (test `eq') kept by the caller (the journal); its
keys are `projection', `head', `processed', `last-cons', `last-snapshot'
and `view'.  A hash table is used because `puthash' always mutates in
place, where `plist-put' conses a new plist when a key first appears.
When RECORDS is the same list grown at the tail and the last processed
record is unchanged, only the new records are handled into the kept
projection and the block objects of unchanged records are reused; otherwise
the view is rebuilt from scratch.  Correctness never rests on the fast
path: a changed head, an empty cache, or an in-place amendment of the last
record forces a full rebuild.  The caller owes the precondition that earlier
records are not amended in place -- the append-only journal keeps it."
  (let* ((head records)
         (processed (or (gethash 'processed cache) 0))
         (projection (gethash 'projection cache))
         (last-cons (gethash 'last-cons cache))
         (incremental (and projection
                           (eq head (gethash 'head cache))
                           (> processed 0)
                           last-cons
                           (equal (gethash 'last-snapshot cache)
                                  (car last-cons))))
         (new-last last-cons)
         (count processed))
    (if incremental
        ;; Continue from the tail cons: only the records appended since the
        ;; last call are handled, and no unchanged block is consed again.
        (cl-loop for cell on (cdr last-cons)
                 do (yeah-ui--handle projection (car cell) count)
                 (setq new-last cell
                       count (1+ count)))
      (setq projection (yeah-ui--fresh-projection)
            count 0)
      (cl-loop for cell on records
               do (yeah-ui--handle projection (car cell) count)
               (setq new-last cell
                     count (1+ count)))
      (puthash 'projection projection cache)
      (puthash 'head head cache))
    (puthash 'processed count cache)
    (puthash 'last-cons new-last cache)
    (puthash 'last-snapshot (and new-last (copy-sequence (car new-last))) cache)
    (let ((view (yeah-ui--finalize projection)))
      (puthash 'view view cache)
      view)))

(provide 'yeah-ui)
;;; yeah-ui.el ends here
