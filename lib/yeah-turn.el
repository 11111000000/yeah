;;; yeah-turn.el --- one turn of the model -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; One turn of the agent loop: ask the model, take the tool calls it asked
;; for, decide whether each of them may run, run them together, write what
;; happened into the append-only log, and hand the results back so that
;; the model can answer again.
;;
;; The turn does not know how the model is reached.  It is handed a
;; TRANSPORT: a function of (PROMPT CALLBACK) that calls CALLBACK with the
;; model's answer.  The shape of the answer is the one gptel uses, because
;; gptel is the transport:
;;
;;   a string
;;       the model has answered with text;
;;
;;   (tool-call . ((TOOL ARGS CB) ...))
;;       the model has asked for tools; CB continues the conversation once
;;       the result of the call is known.
;;
;; The transport in `lib/yeah-gptel.el' is the one that speaks gptel; the
;; transport in the checks is a fake.  Nothing else in the kernel knows
;; that gptel exists.
;;
;; What the turn owns is the part that must not be given away: the
;; permission system decides whether a call may run, the registry decides
;; whether its arguments are well formed, the scheduler decides what runs
;; together, and the log remembers what happened.  The model proposes; it
;; does not decide.

;;; Code:

(require 'cl-lib)
(require 'yeah-answer)
(require 'yeah-i18n)
(require 'yeah-model)
(require 'yeah-context)
(require 'yeah-state)
(require 'yeah-loop)
(require 'yeah-tools)
(require 'yeah-mask)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-events)
(require 'yeah-handoff)
(require 'yeah-approval)
(require 'yeah-result)
(require 'yeah-compact)
(require 'yeah-process)
(require 'yeah-scheduler)
(require 'yeah-run-context)
(require 'yeah-todo)
(require 'yeah-destructive)

;; A tool of the model is a gptel-tool struct when gptel is loaded, and a
;; plist with a :name key otherwise; the checks use the latter.
(declare-function gptel-tool-p "gptel" (object))
(declare-function gptel-tool-name "gptel" (tool))

(cl-defstruct (yeah-turn (:constructor yeah-turn--make))
  "One run of the agent loop.

SESSION is the session the run writes into. STATE is the state of the
machine. STATES is the list of states the run has been in, in order.
CALLS is the number of tool calls dispatched. TURNS is the number of
times the model was asked. DONE says whether the model has finished.
REFUSALS is the number of the calls the permission system refused, and
MAX-REFUSALS is the budget of those refusals.
ERROR holds the reason when the run stopped for a reason of its own.
TOOLS-REGISTRY is the registry snapshot of this run, or nil for the
shared one.  WORK-STATE holds what the tools of this run have done, the
newest result first: the nudge that follows a silence of the model carries
it, so that the model continues instead of starting the work over.

PENDING-CALLS holds the tool calls that arrived while another batch was
running, in the order they arrived.  PENDING-RESULTS holds the batches that
have settled and whose results the model has not seen yet.  ACTIVE-KEYS holds
the keys of the calls that run or wait to run, so that the same call is never
run twice."
  (session nil)
  (state 'idle)
  (states nil)
  (calls 0)
  (turns 0)
  (done nil)
  (done-notified nil)
  (error nil)
  (budget yeah-context-default-budget)
  (id nil)
  (cancelled nil)
  (on-done nil)
  (steer-source nil)
  (nudges 0)
  (max-nudges 0)
  ;; The budget of the nudges pays for the nudges that no effect answered.
  ;; A provider that answers with an empty message after the tools of the
  ;; model have come back is noisy, and the noise does not spend the budget:
  ;; the model has acted.  `nudge-calls' remembers how many tools the run had
  ;; called when it last nudged, and `silent-nudges' counts the nudges that
  ;; answered an empty message.
  (nudge-spent 0)
  (nudge-calls 0)
  (silent-nudges 0)
  ;; NUDGE-UNANSWERED is the nudge that was paid for and that no effect has
  ;; answered yet.  The budget of the nudges pays for the nudges that no
  ;; effect answered, and a nudge that the model answered with a call of a
  ;; tool is answered: the payment of it is given back when the run calls
  ;; the next tool.  The live run of 2026-11-30 spent two of its three
  ;; nudges in the first fifteen seconds -- the model described the work it
  ;; was going to do, and the run paid for both -- and the run had no
  ;; supervision left for the thirty minutes that followed.
  (nudge-unanswered nil)
  ;; RESULT-NUDGES counts the nudges that answered an answer of the model
  ;; which reported a result without the call of `finish'.  A supervised run
  ;; ends through `finish' (wave 53), so such an answer is not a completion
  ;; and the run says so instead of looking done.
  (result-nudges 0)
  ;; REFUSALS counts the calls that the permission system did not let run,
  ;; and MAX-REFUSALS is the budget of those refusals.  A model that keeps
  ;; calling a tool that was refused spends the budget of the run on
  ;; nothing: the run asks the model again, the model calls the same
  ;; refused tool again, and the run never ends.  The budget bounds that
  ;; loop, and LAST-REFUSAL is the refusal that happened last: the tool and
  ;; the reason of it.
  (refusals 0)
  (max-refusals 0)
  (last-refusal nil)
  ;; REFUSED-TOOLS holds the tools the permission system refused in
  ;; this run: the budget of the refusals counts the distinct tools,
  ;; and a repeat hears the same refusal with a stronger word.
  (refused-tools nil)
  ;; MAX-CALLS is the budget of the calls of the tools of the run, and
  ;; WRAP-UPS counts the demands for the report that the budget spent.  The
  ;; budgets of the kernel bound the context, the nudges, the refusals and
  ;; the retries; none of them bounds the work of the run, and the live run
  ;; of 2026-12-01 made four hundred and eighty-one calls of the tools for
  ;; a question that one call answers.
  (max-calls 0)
  ;; MAX-OUTPUT is the budget of the output tokens of the run.  The spend
  ;; of a run can be its thinking: the live turn of 2026-12-10 (the turn
  ;; of 13:37 of session-3-9c44f5) spent 88,971 output tokens on its own
  ;; reasoning -- the model announced its final answer four times and never
  ;; called `finish' -- while every other budget stayed green: forty-eight
  ;; calls under the budget of the calls and twenty minutes under the
  ;; deadline.  The budget of the output tokens bounds that spend.
  (max-output 0)
  ;; MAX-SESSION-TOKENS is the ceiling of the tokens the session of the
  ;; run may spend across all of its runs (wave i154): the sum travels
  ;; over every `usage' record of the session, and zero bounds nothing.
  ;; A run whose session crossed the ceiling refuses its next batch of
  ;; work and asks for the report, like the budgets of the calls and
  ;; of the output tokens.
  (max-session-tokens 0)
  (wrap-ups 0)
  ;; DELIVERY-NUDGED says the run already refused one `finish' that
  ;; carried no words for the person.  The provider shape whose prose
  ;; lives in thinking (the live session of 2026-12-11, session-2-e8ed40,
  ;; wrote 436 records of reasoning and no assistant-message) ends its
  ;; runs through `finish' with a summary that reports the answer instead
  ;; of answering.  The first such finish is refused with the truth; a
  ;; second one delivers the final block of the thinking as the message,
  ;; marked as coming from thinking, so the person receives the words the
  ;; model composed.
  (delivery-nudged nil)
  ;; DELIVERY-SYNTHESIZED says the run already refused a finish with the
  ;; synthesis demand (wave i84): the model was told, in the words of the
  ;; protocol, to put the composed answer on the message channel.  The
  ;; finish that follows without words is accepted, and the final block
  ;; of the thinking is delivered with its head cleaned (wave i85) --
  ;; a run that ignored the explicit demand has said all it will say.
  (delivery-synthesized nil)
  ;; SUMMARY-PROMOTED says the kernel delivered the finish's own
  ;; summary as the message of the run (wave i110): the finish record
  ;; carries the mark, so the reader of the journal sees a promotion,
  ;; not a silent leap.
  (summary-promoted nil)
  ;; OUTPUT-WARNING-GIVEN says the run already told the model the budget
  ;; of its output tokens is nearly spent: the warning rides once, with
  ;; the results of the batch that crossed the threshold, and a model
  ;; that heard it once does not need to hear it with every result.
  (output-warning-given nil)
  ;; BUDGET-CHECKPOINT-GIVEN says the run already wrote the state file
  ;; of its work budget: the checkpoint rides once, at the share of the
  ;; work budget `yeah-turn-budget-checkpoint-fraction' names, and the
  ;; model can pass its path to a handoff instead of re-summarizing.
  (budget-checkpoint-given nil)
  ;; OUTPUT-CHECKPOINT-GIVEN says the run already wrote the state file
  ;; of its output budget (wave i323): the checkpoint rides once, at
  ;; `yeah-turn-output-checkpoint-at' percent of the full budget, at
  ;; the settle that crossed the percent -- strictly before the
  ;; refusal that the spent budget can hand the next ask.
  ;; OUTPUT-CHECKPOINT-PATH holds the path of that file until the
  ;; notice of the next delivery carries it to the model.
  (output-checkpoint-given nil)
  (output-checkpoint-path nil)
  ;; OUTPUT-CHECKPOINT-FILE holds the path of the checkpoint file of the
  ;; output budget for as long as the run lives (wave i338): the notice
  ;; road clears OUTPUT-CHECKPOINT-PATH once the model has read it, and
  ;; the kernel handoff at the spent budget must still find the file to
  ;; refresh and to name.
  (output-checkpoint-file nil)
  ;; SHORT-MESSAGE-SEEN counts the short answers of the run: an alist
  ;; of the trimmed text to the number of the asks that carried it.
  ;; One short answer is a stray token the degenerate provider shape
  ;; leaves on the channel (wave i83); the same short answer on two
  ;; asks or more is the answer the model chose to write -- the live
  ;; run of 2026-12-19 answered `OK' on the message channel at every
  ;; ask, and the person read every `OK'.  The repeats turn the stray
  ;; honest: the guard of the delivery treats the word as an answer.
  (short-message-seen nil)
  ;; SHORT-MESSAGE-DELIVERED says the kernel already journaled the
  ;; repeated short answer as the message of the run: the promotion
  ;; rides once, and a finish that follows cannot double it.
  (short-message-delivered nil)
  ;; READ-SINCE-WRITE counts the settled calls of the run that read the
  ;; world without touching it, since the last call that may have
  ;; changed it.  WRITE-DROUGHT-FLAGGED says the write-drought demand
  ;; of the current drought already rode to the model: one demand per
  ;; drought, a write opens the next one (the class «death on reads»:
  ;; the live run of 2026-12-15 made 98 reading calls, wrote nothing,
  ;; -- and the whole run was lost).
  (read-since-write 0)
  (write-drought-flagged nil)
  ;; HANDOFF-GIVEN says the run already ended itself with `handoff': the
  ;; tool is allowed once per run, and a second call is the model asking
  ;; for a transition it already made.  HANDOFF-DATA holds the settled
  ;; plist of that one call -- the controller reads it to build the
  ;; continuation, and no global state carries the chain.
  (handoff-given nil)
  (handoff-data nil)
  ;; HANDOFF-FAIL-COUNT counts the handoff calls of this run whose
  ;; contract the tool refused, and HANDOFF-FAIL-FIELD holds the field
  ;; the last refusal named.  A model that trims a field word by word
  ;; needs to be told, with a number, that trimming will not converge:
  ;; the live run of 2026-12-16 spent 14 attempts shrinking `next_step`
  ;; (1622 -> 1151) and never crossed the limit.  The count rides to the
  ;; handler through a dynamic binding at dispatch, so the error the
  ;; model reads escalates with every refusal.
  (handoff-fail-count 0)
  (handoff-fail-field nil)
  ;; HANDOFF-LAST-ARGS holds the arguments of the last handoff call
  ;; this run made and the tool refused: a call that repeats them byte
  ;; for byte is refused with the road named instead of the same error
  ;; again -- the live run of 2026-12-15 spent twelve identical
  ;; attempts on one field without changing a byte.
  (handoff-last-args nil)
  ;; COMPACTION-RETRIES counts the tries of the summary of the context that
  ;; the provider dropped.  The summary is a request like any other, and the
  ;; request of the model is asked again when the provider drops it.
  (compaction-retries 0)
  ;; INPUT-TOKENS and OUTPUT-TOKENS are the tokens the provider reported for
  ;; the requests of the run, and COMPACTIONS counts the summaries of the
  ;; context that the run took.  The run keeps them so that it can say what
  ;; it has cost without walking the journal again.
  (input-tokens 0)
  (output-tokens 0)
  ;; LAST-USAGE is the usage the run wrote last, as the provider reported
  ;; it: the input, the output, the cache of the request and the tokens it
  ;; served from the cache.  The transport hands the info of a request to
  ;; every shape of it -- the text of the model, the tool it calls, the
  ;; empty message after the batch of the tools -- and the shapes of one
  ;; response carry the same numbers: the run writes the usage of a
  ;; request once, and a conversation that does not grow is not a new
  ;; request.
  (last-usage nil)
  ;; LAST-STOP-REASON is the finish reason the provider named for the
  ;; last response, as the transport read it off the answer (wave i354):
  ;; "length" is the word of a cut response, "stop" and "tool_calls"
  ;; are the words of whole ones.  When the provider named no reason --
  ;; a stall, an older transport -- the cut is read from LAST-USAGE as
  ;; wave i335 read it.
  (last-stop-reason nil)
  (compactions 0)
  (started-at nil)
  ;; A request that the provider dropped is asked again (wave 48).  RETRIES
  ;; counts the tries of the request that is being asked now, MAX-RETRIES is
  ;; the budget of those tries, and PROMPT is the question of the last
  ;; request, so that the retry asks the same question.
  (retries 0)
  (max-retries 0)
  (prompt nil)
  ;; ORIGINAL-PROMPT is the question the run was opened with.  PROMPT is
  ;; the question of the last request and a continuation carries a nudge
  ;; in it, so the question of the person survives only in the journal --
  ;; and the journal is read through the window of the transcript, where
  ;; the newest work evicts the oldest lines.  The question is what the
  ;; run answers, and the run carries it in the head of every request:
  ;; the live run of 2026-12-01 answered an analysis of the project when
  ;; the person had asked for an analysis of the session, because the
  ;; question had fallen out of the window and the summary of the last
  ;; compaction still carried the goal of the run before it.
  (original-prompt nil)
  ;; BASH-READ-STREAK counts the bash calls of the run whose commands
  ;; only read files, in a row.  A model that reads through `sed' and
  ;; `awk' asks the provider again for every line range it wants, and
  ;; the live run of 2026-12-08 spent thirteen requests and two minutes
  ;; re-reading the same eight lines of two files.  The streak is the
  ;; count the micro-loop guard of the run watches.
  (bash-read-streak 0)
  ;; MUTATING-CALLS counts the settled calls of this run that may have
  ;; changed the world: a tool of a writing kind, a bash command that is
  ;; not a reading one.  BASH-ANSWERS holds the reading bash commands
  ;; that settled, each with the count of the mutations of that moment.
  ;; The repeat guard reads both: an exact repeat of a reading command
  ;; with no mutation in between asks the provider for an answer the
  ;; context already holds (the live run of 2026-12-11 asked
  ;; `git log v0.11.0..HEAD' five times and paid a roundtrip for every
  ;; one).
  (mutating-calls 0)
  (bash-answers nil)
  ;; REASONING-SEEN is the reasoning text the run has already written
  ;; into its journal.  A streamed request hands the run the road in
  ;; pieces while it is written, and hands it the whole road again at
  ;; the end; the pieces already written are remembered here, so the
  ;; journal keeps the road once and a client sees it live.
  (reasoning-seen "")
  ;; REASONING-BUFFER holds the unseen reasoning the fold has not
  ;; written yet: the deltas of one stream land in the journal as a few
  ;; folded records, not as a record per word (wave i44).
  (reasoning-buffer "")
  ;; GUIDANCE is the text the harness gives the model with the first
  ;; prompt of the run: the rules of the mode, the tools of looking and
  ;; the tool that ends the run.  A model that hears the rules only in a
  ;; refusal hears them after it has broken them -- the live session of
  ;; 2026-12-03 called bash, todo_add and a browser tool in plan mode
  ;; and spent the budget of the refusals before it adapted.
  (guidance nil)
  ;; The write-drought nudges of this run, in order: the second identical
  ;; drought demand escalates to the handoff demand -- the live session
  ;; of 2026-12-18 (session-10-116ad) read the same demand three times
  ;; and changed its behavior only when the budget nudge arrived.
  (drought-count 0)
  ;; REQUEST-MODEL is the name of the model the last request of the run
  ;; ran on, as the transport reported it.  The model of a session is
  ;; bound around the call of the transport and is gone when the run
  ;; ends; a summary that names the model of the service instead names a
  ;; model that never answered, and the sessions of 2026-12-05 paid for
  ;; that confusion in their own analysis.
  (request-model nil)
  ;; MODEL-OVERRIDE is the model the run fell back to: a provider that
  ;; never answered spent the retry budget of its backend, and the run
  ;; asks the rest of its question on the backend of another account.  The
  ;; owner decided on 2026-12-05 that a run the provider silenced is a
  ;; failure of the agent, and the fallback is the road that serves the
  ;; decision: an agent that switches does not fall.
  (model-override nil)
  ;; MODELS-TRIED holds the models this run already asked, newest
  ;; first: the walk of the backends visits every backend once, and a
  ;; backend that failed after the first hop does not end the run
  ;; while an untried account still holds quota.  The live run of
  ;; 2026-12-16 16:21 UTC fell from a spent account to the backend of
  ;; the service -- spent too -- and ended failed with two more
  ;; accounts configured; the owner decided on 2026-12-16 that the
  ;; walk does not stop after one hop.
  (models-tried nil)
  ;; BACKENDS-TRIED holds the backend keys this run already asked, as
  ;; `yeah-model-backend-key' names them.  The live session of
  ;; 2026-12-30 (session-4-6072d6) fell nine times in a row between
  ;; four accounts because the walk compared a candidate with the one
  ;; model that had just failed, not with every backend the run had
  ;; already asked: zai/glm-5.3-flash and zai/glm-5.3 are two names of
  ;; one account, and the walk asked that account twice.  A backend is
  ;; asked once per run.
  (backends-tried nil)
  ;; BACKENDS-EXHAUSTED holds the backends whose quota the provider
  ;; named as spent.  A spent account is a circuit breaker, not a retry:
  ;; no ask returns the quota, and the run does not walk back into the
  ;; same account while another account still holds quota.
  (backends-exhausted nil)
  (model-fsm nil)
  (input nil)
  (deadline-timer nil)
  ;; DEADLINE-DEMAND-GIVEN: the kernel demanded the handoff before the
  ;; deadline (the grace window); the interrupt at the deadline is the
  ;; last resort after the demand, not the plan.
  (deadline-demand-given nil)
  (tools-registry nil)
  (tools-used nil)
  (work-state nil)
  (transport nil)
  (answerer nil)
  (pending-answer nil)
  (pending-calls nil)
  (pending-results nil)
  (active-keys nil)
  (pending-permissions nil)
  (permissions 0)
  (settlements nil)
  (turn-event-id nil)
  (compaction-failures 0))

(declare-function gptel-abort "gptel-request" (buffer))
(declare-function gptel-fsm-info "gptel-request" (fsm))

(defcustom yeah-turn-nudge-message
  "Continue the work you were doing: call the tools you still need. Do not start the task over. When the work is done, say what you did and stop."
  "Prompt sent as a visible completion nudge when enabled for a run."
  :type 'string
  :group 'yeah)

(defcustom yeah-turn-delivery-summary-min-chars 512
  "The threshold of a summary the run may end on without a refusal.
A finish whose summary holds at least this many characters is the
answer the model wrote where it stood: the kernel delivers the
summary as the message of the run instead of sending the model
around the ladder of refusals to say the same words again.  The
live session of 2026-12-13 (session-2-885f36) wrote summaries of
hundreds of characters beside its finish -- the person read them in
the client while the journal swore the person had received no
words; the promotion makes the journal tell the truth (wave i110).
A summary below the threshold is not an answer: the guard refuses
it the way it refuses an empty finish."
  :type 'natnum
  :group 'yeah-turn)

(defcustom yeah-turn-delivery-thinking-min-chars 512
  "Characters a final block of thinking must hold to earn the delivery guard.
A `finish' that arrives with no message text of the run is refused only
when the model composed something substantial in its thinking after the
last tool result: a tool-only run ends with its summary as it always
did, and a few words of planning before `finish' are not an answer that
was lost.  The live final block of session-2-e8ed40 is thousands of
characters; the threshold keeps the guard off the runs it was not made
for."
  :type 'integer
  :group 'yeah)

(defcustom yeah-turn-delivery-thinking-max-chars 16384
  "Characters of the final block of thinking the delivery may carry.
The block is taken from its end, because the end is where the model
composed the answer it believed it was writing as its message; a longer
road is folded, not lost, and the record says where it came from."
  :type 'integer
  :group 'yeah)

(defcustom yeah-turn-bash-answer-memory 8
  "Reading bash commands the repeat guard remembers.
The memory holds the commands that settled most recently, each with the
count of the mutating calls of the moment it settled.  A value of zero
turns the guard off: a run that remembers nothing repeats everything."
  :type 'integer
  :group 'yeah)

(defcustom yeah-turn-delivery-min-text-chars 32
  "Characters an assistant-message must hold to count as delivered words.
The content channel of a reasoning model can hand back a stray first
token -- the live session of 2026-12-11 (session-2-b6f2e4) delivered
the single character `T' over a full answer that lived in its thinking,
and the guard of wave i75 counted the letter as words.  A message below
the threshold is a degenerate delivery: the finish that arrives beside
it is refused, and the final composition of the thinking is delivered
in its place, marked as coming from thinking."
  :type 'integer
  :group 'yeah)

(defun yeah-turn--substance-p (text)
  "Return non-nil when TEXT is a message of at least the substance.
The measure is `yeah-turn-delivery-min-text-chars': a message below the
threshold is a stray token the degenerate provider shape leaves on the
content channel -- the live session of 2026-12-11 carried `T', `Ж' and
`С' that way -- and not words a person can read."
  (and (stringp text)
       (>= (length text) yeah-turn-delivery-min-text-chars)))

(defcustom yeah-turn-default-max-nudges 3
  "Default completion nudge budget.
The budget is positive: a run of the kernel is supervised unless a caller
asks for no supervision at all (a budget of zero).  A supervised run is
nudged when the model describes its next step instead of taking it, or when
it reports a result that no tool backs; the nudge names the tools the run
has not called yet.  A run that spends its budget without an effect says so
in the journal instead of looking done, and a run that is not supervised ends
as soon as the model answers with text."
  :type 'integer
  :group 'yeah)

(defcustom yeah-turn-bash-read-limit 5
  "The run of reading one-liners through bash a turn may see in a row.
A model that reads files through `sed' and `awk' instead of the `read'
tool asks the provider again for every line range it wants, and the
live run of 2026-12-08 10:57 spent thirteen requests and two minutes
re-reading the same eight lines of two files.  After this many
consecutive bash calls whose commands only read files, the batch is
refused with the text that names the `read' tool, and the streak
starts over."
  :type 'integer
  :group 'yeah)

(defcustom yeah-turn-bash-read-refusal
  "Reading files with bash one-liners (sed, awk, head, tail, cat, python) after a run of consecutive calls: use the `read' tool (path, offset, limit) instead. It is one call, it is cheaper, and its result reaches you the same way."
  "The text the run receives when its reading streak crosses the limit.
It names the `read' tool (path, offset, limit) instead of sed, awk,
head, tail, cat and python one-liners: one call, cheaper, and the
result reaches the model the same way."
  :type 'string
  :group 'yeah)

(defcustom yeah-turn-default-max-refusals 5
  "Default budget of the refusals of a run.
A refusal is a call that the permission system did not let run: the rules
denied it, the person rejected it, or the path it names is outside the
workspace of the run.  The budget bounds a run that keeps calling a tool
that was refused: without it the run asks the model again and again, and
the model calls the same refused tool again and again, and the run never
ends.  When the budget is spent the run ends as a failed run, and the
journal names the tool that was refused and why it was refused."
  :type 'integer
  :group 'yeah)

(defcustom yeah-turn-finish-assisted t
  "Let the harness finish a run that reported its result and spent its nudges.
A model that answered with a result report until the budget of the nudges
was spent did the work and told about it -- the only thing missing is the
call of `finish'.  When this is on, the harness ends such a run with the
model's last report as its summary, and the journal says so: the finish
record carries `assisted', and a reader of it knows the call was the
harness's, not the model's.  A run that never reported a result -- only
plans and silences -- still ends as a failed run: there is nothing honest
to finish with."
  :type 'boolean
  :group 'yeah)

(defcustom yeah-turn-default-max-calls 200
  "Default budget of the calls of the tools of a run.
A budget of zero bounds no run.  The live run of 2026-12-01 made four
hundred and eighty-one calls of the tools for a question that the digest of
the project answers in one, and nothing in the kernel stopped it: the
budgets of the kernel bound the tokens of the context, the nudges, the
refusals and the retries, and not the work of the run.  When the budget is
spent the run asks the model for its report instead of another call, and a
model that does not report ends the run as a failed run that says so."
  :type 'integer
  :group 'yeah)

(defcustom yeah-turn-calls-delivery-reserve 2
  "How many calls of the budget of the calls belong to the delivery.
The line sits reserve calls before the end of the budget: work that
runs behind the line is refused, and the calls behind the line belong
to `finish' or `handoff' -- the answer the person reads and the handoff
the next run continues from.  The owner decided the same line for the
output tokens on 2026-12-17 (docs/PLAN.md §18.5): the work of a run
must not eat the budget its answer travels on.  A reserve of zero
restores the road the kernel owned before, where the work runs to the
full budget and the report is asked for only after it is spent."
  :type 'integer
  :group 'yeah)

(defcustom yeah-turn-default-max-output 131072
  "Default budget of the output tokens of a run.
A budget of zero bounds no run.  The tokens are the ones the provider
reported for the settled requests of the run -- the same numbers
`run-status' names -- and the spend of a run can be its thinking: the
live turn of 2026-12-10 (the turn of 13:37 of session-3-9c44f5) spent
88,971 output tokens on its own reasoning, announced its final answer
four times and never called `finish', and the answer arrived empty
twenty minutes in, while forty-eight calls of the tools stayed under the
budget of the calls and the twenty minutes stayed under the deadline.
The budget ladder of 2027-01-01 -- one task, three budgets, the journals
p2-w5-32k / p2-w5-64k / p2-w5-128k -- measured this default: 32768 completed
through three handoffs (20.8 minutes, 94,479 output tokens), 65536 ended at
the chain limit without completing (four handoffs, 233,105 tokens -- the
middle ground spent its budget on thinking), and 131072 completed in one turn
(16.4 minutes, 56,614 tokens, no burst over 8,000).  The default rides the
measured winner, beside the bound of one response (yeah-gptel-max-response-
tokens), and one replay per leg is the recorded caveat of the ladder (the
owner declined more).  When the settled
output of the run reaches the budget, the run asks the model for its
report instead of another call, exactly as the budget of the calls
does; a model that keeps calling ends the run as a failed run that
says so."
  :type 'integer
  :group 'yeah)

(defcustom yeah-turn-request-timeout-seconds 900
  "Seconds a request of the model may stay without any answer.
The watchdog is armed around every call of the transport -- the first
ask and every continuation alike -- and an answer of the transport,
any answer, cancels it.  When it fires, the run dies the death a
provider error gives it: an `error' record that names the bound, and
the state `failed' -- the road of the spent quota, which does not
retry.  The live session of 2026-12-19 (session-4-322527) held the
proof the bound is needed: 69 requests, the last one started and
never returned, and the deadline of the run could not fire, because
its demand is checked between the requests of the model, and a
request that never returns hands the kernel no tick to check it in.
A bound of zero arms nothing: the run keeps waiting, the way the
kernel waited before the watchdog existed."
  :type 'integer
  :group 'yeah)

(defcustom yeah-turn-output-warning-fraction 0.8
  "The share of the budget of the output tokens that warns the model.
The warning rides with the results of the batch that crosses the share:
the model reads it before it thinks again, and it can wrap the work up
with what it has established instead of losing the next batch to the
refusal of the spent budget.  The live turn of 2026-12-10, the
session-2-f0236e, met the refusal at 39,936 tokens of a budget of
32,768 -- the model read the demand only after the batch it asked for
was refused.  A fraction of zero warns nobody; a fraction of one or
more never warns before the budget is spent."
  :type 'number
  :group 'yeah)

(defcustom yeah-turn-budget-checkpoint-fraction 0.65
  "The share of the work budget at which the kernel writes a checkpoint.
The checkpoint is a state file the model can pass to `handoff' instead of
re-summarizing the run: the last message of the run and the tail of its
reasoning, written by the kernel before the budget is spent.  The live
session of 2026-12-30 spent five of its fourteen turns before the first
edit and handed off from memory each time; a checkpoint at 65% gives the
handoff a file the kernel knows exists.  A fraction of zero writes no
checkpoint.  The default budget is not raised: the checkpoint makes the
existing budget useful, it does not spend more of it."
  :type 'number
  :group 'yeah)

(defcustom yeah-turn-output-checkpoint-at 65
  "The percent of the full output budget at which the kernel writes a checkpoint.
The checkpoint is the handoff state file of the run: the last message the
run delivered and the tail of its reasoning, written by the kernel at the
settle that crossed the percent -- strictly before any refusal of the next
ask on the spent budget itself.  The checkpoint of the work budget
\(`yeah-turn-budget-checkpoint-fraction') rides at a share of the work
line; this one rides at a percent of the whole budget, so the file exists
even when the delivery reserve moves the work line.  At the spent budget
the kernel settles the handoff itself from this checkpoint (wave i338):
it refreshes the file with the last words of the run and hands off from
it, so the model is never asked for a handoff it can no longer afford.  A
percent of zero or of one hundred writes no checkpoint -- and turns the
kernel road off with it: the demand road of the spent budget stands."
  :type 'integer
  :group 'yeah)

(defcustom yeah-turn-output-delivery-reserve-fraction 0.2
  "The share of the budget of the output tokens reserved for the delivery.
The owner decided on 2026-12-17 (docs/PLAN.md §18.5) that the answer of
the run must fit the budget its work left behind: the work of the run --
every tool batch that is not `finish' or `handoff' -- is refused once
the spend crosses the work line, which is the budget minus this share
\(but never less than `yeah-turn-output-delivery-reserve-floor'), and
the tokens behind the line belong to the delivery of the answer.  A
fraction of zero restores the road the kernel owned before, where the
work runs to the full budget."
  :type 'number
  :group 'yeah)

(defcustom yeah-turn-output-delivery-reserve-floor 4096
  "The floor of the delivery reserve, in output tokens.
A small budget whose share would fall under the floor keeps the floor:
the delivery of an answer needs a minimum of tokens to be written in."
  :type 'integer
  :group 'yeah)

(defcustom yeah-turn-default-max-session-tokens 4000000
  "Default ceiling of the tokens a session spends across all of its runs.
A ceiling of zero bounds no session.  The sum is the one the journal
keeps: every settled request of every run of the session wrote one
`usage' record, and the ceiling counts its input and output together --
the runs before this one paid into the same session too.  The live
sessions of 2026-12-18 (zai_3/glm-5.3-flash) spent 102,870 input and
20,587 output tokens in one run, and a session that keeps running
without a ceiling pays without an end: when the ceiling is spent the
run refuses the next batch of work and asks for the report, the same
way the budgets of the calls and of the output tokens do, and a model
that keeps calling ends the run as a failed run that names the ceiling."
  :type 'integer
  :group 'yeah)

(defcustom yeah-turn-deadline-handoff-grace 120
  "Seconds before the deadline when the kernel demands the handoff.
The owner decided on 2026-12-17 that the deadline of a run
must not silently eat the work of its last turn: the kernel demands
the handoff while there is still time to write one, and the interrupt
at the deadline is the last resort, not the plan.  A grace of zero
restores the interrupt-only road the kernel owned before."
  :type 'number
  :group 'yeah)

(defcustom yeah-turn-write-drought-requests 20
  "Number of reading calls a run may make without a write.
Past this number the write-drought demand rides with the next
result.  The class «death on reads» is measured, not guessed: the
live run of 2026-12-15 made 98 reading calls, wrote nothing, and the
whole run was lost.  The demand is one line -- make a minimal write
or hand off -- and it rides once per drought; a write resets the
count and opens the next drought."
  :type 'natnum
  :group 'yeah)

(defcustom yeah-turn-default-max-wrap-ups 2
  "How many times a run may ask for its report before it ends.
The run asks for the report when the budget of its calls is spent, and a
model that answers with another call has not reported.  Two demands are
enough: a model that keeps calling tools after the second demand is not
going to report, and the run must not live for ever."
  :type 'integer
  :group 'yeah)

(defcustom yeah-turn-default-max-retries 2
  "How many times a request that the provider dropped is asked again.
A provider that drops the connection (a timeout of the transport, a closed
connection, a server that is too busy) did not refuse the request: the
request is asked again, and this budget bounds the tries.  A request that the
provider refused for a reason of its own (an HTTP status of the client, a
refusal of the model) is not asked again: the run fails and says why."
  :type 'integer
  :group 'yeah)

(defcustom yeah-turn-retry-delays '(5 30)
  "Seconds a retry of a dropped request waits before it asks again.
The first entry waits before the first retry, the last entry waits before
every later ask, and the fallback of a silent provider waits the last entry
too.  A provider that was silent needs the time to come back, and a retry
that fires at once spends the budget of the run on the same silence: the
owner decided on 2026-12-05 that such a run is a failure of the agent, and
the wait is the cheaper half of the recovery.  Nil or an empty list asks
again at once, as the kernel always did before the wave i15."
  :type '(repeat number)
  :group 'yeah)

(defcustom yeah-turn-partial-answer-limit 8192
  "How many characters of a delivered answer a stall keeps in the journal.
A provider that went silent after delivering text leaves the run that
text: the record keeps its tail, because the model continues from where
it stopped, and a cut that kept the beginning alone would hide the place.
The exact character and byte counts travel beside the text either way."
  :type 'integer
  :group 'yeah)

(defconst yeah-turn--busy-statuses '(429 500 502 503 504 529)
  "The HTTP statuses of a provider that is busy or unwell.
The request that met one of them may be asked again: the provider did not
answer, and it did not refuse.")

;;;; Status codes and transport retries

(defun yeah-turn--status-code (info)
  "Return the HTTP status of INFO as an integer, or nil when there is none.
The transport of gptel reports the status as a string ("529"), and a check
that only knows the integer would never see the busy provider of the wire."
  (let ((status (and (listp info) (plist-get info :http-status))))
    (cond ((integerp status) status)
          ((and (stringp status) (string-match-p "\\`[0-9]+\\'" status))
           (string-to-number status))
          (t nil))))

(defconst yeah-turn--failure-classes
  '(:quota-exhausted :rate-limited :auth-failed :transport-failed
    :provider-refused)
  "The structured failures a provider adapter may report in INFO.
The classification is the provider's fact; the turn loop decides retry
or fallback from it, never from a provider's prose.")

(defun yeah-turn--failure-class (info)
  "Return the structured failure class of INFO, or nil when it names none.
The provider adapter sets `:yeah-failure'.  A caller without that field
still gets a conservative class from the HTTP status: 429 is transient
rate limiting, a client refusal is final, and a transport without a
status is retryable.  Quota exhaustion must be classified by the
provider; the status alone cannot tell a per-minute limit from a spent
account."
  (when (and (listp info)
             (or (plist-get info :yeah-failure)
                 (plist-get info :error)
                 (plist-get info :http-status)
                 (plist-get info :status)))
    (let ((class (plist-get info :yeah-failure))
          (status (yeah-turn--status-code info)))
      (cond
       ((memq class yeah-turn--failure-classes) class)
       ((equal status 429) :rate-limited)
       ((equal status 401) :auth-failed)
       ((or (null status)
            (memq status yeah-turn--busy-statuses))
        :transport-failed)
       (t :provider-refused)))))

(defun yeah-turn--quota-failure-p (info)
  "Return non-nil when INFO names a spent account quota."
  (eq (yeah-turn--failure-class info) :quota-exhausted))

(defun yeah-turn--failure-name (failure)
  "Return the journal name of the keyword FAILURE."
  (when failure
    (let ((name (symbol-name failure)))
      (if (string-prefix-p ":" name)
          (substring name 1)
        name))))

;; Compatibility helper for old callers that carry a raw reason without
;; the structured info.  The turn loop uses `yeah-turn--failure-class' and
;; the provider adapter classifies the spelling before the decision.
(defun yeah-turn--quota-error-p (reason)
  "Return non-nil when REASON reports a spent quota of the account.
A provider that answers `rate_limit_exceeded' with a limit-exhausted or
quota text has spent the account, not the road: no ask returns the quota,
and the reset the answer names is hours away.  The live run of 2026-12-15
met one, and the kernel spent two retries on it before it fell.

REASON may be a string or the plist the provider answered with: the
live wire of 2026-12-16 carried the quota as a plist of
`:code', `:message' and `:type' -- a check that only reads strings
reads nothing (the unit test that fed a string proved nothing about
the road)."
  (let ((texts (cond
                ((stringp reason) (list reason))
                ((listp reason)
                 (delq nil
                       (list (plist-get reason :message)
                             (plist-get reason :error)
                             (and (stringp (plist-get reason :code))
                                  (plist-get reason :code)))))
                (t nil))))
    (and texts
         (cl-some (lambda (text)
                    (string-match-p "\\(?:limit exhausted\\|quota\\)"
                                    (downcase text)))
                  texts))))

(defun yeah-turn--retryable-p (info)
  "Return non-nil when the failure described by INFO may be asked again.
The turn retries a transient rate limit or a transport failure.  A
spent quota, an authentication refusal and a provider refusal are final
decisions of that backend: the first may fall back, while the other two
stop and name what the provider said."
  (memq (yeah-turn--failure-class info)
        '(:rate-limited :transport-failed)))

(defun yeah-turn--retry-delay (turn)
  "Return the seconds before the next ask of TURN, or nil for at once.
The retries already spent name the entry: the first retry waits the first
entry of `yeah-turn-retry-delays', and the last entry waits for every later
ask.  A list shorter than the retries spends its last entry on the rest."
  (when (and (listp yeah-turn-retry-delays)
             yeah-turn-retry-delays
             (> (yeah-turn-retries turn) 0))
    (nth (1- (min (yeah-turn-retries turn)
                  (length yeah-turn-retry-delays)))
         yeah-turn-retry-delays)))

(defun yeah-turn--ask-after (turn seconds transport answerer)
  "Ask TURN's model again, on TRANSPORT with ANSWERER, after SECONDS.
SECONDS nil asks at once.  The run does not spin while it waits: a timer
carries the ask, and a run that ended while the timer waited -- it was
cancelled, it met its deadline -- does not ask again."
  (if (and (numberp seconds) (> seconds 0))
      (run-at-time
       seconds nil
       (lambda ()
         (unless (yeah-turn-done turn)
           (yeah-turn--ask turn (or (yeah-turn-prompt turn) "")
                           transport answerer))))
    (yeah-turn--ask turn (or (yeah-turn-prompt turn) "") transport answerer)))

(defun yeah-turn--fold-tail (text limit)
  "Return TEXT keeping its tail when it is longer than LIMIT.
The head is cut, not the tail: the model continues from where it
stopped, and the fold says what the record does not keep."
  (if (and (stringp text) (> (length text) limit))
      (format "…[%d characters cut] %s"
              (- (length text) limit)
              (substring text (- (length text) limit)))
    text))

(defun yeah-turn--partial-answer-info (info)
  "Return the answer INFO reports as delivered, or nil.
The counts travel beside the text: the characters and the bytes the
provider wrote before it went silent, counted exactly, whether the text
is kept whole or by its tail.  A request that delivered nothing returns
nil, and the retry of it is the retry of a drop, as before."
  (let ((text (and (listp info) (plist-get info :delivered-text))))
    (when (and (stringp text) (> (length text) 0))
      (list :text (yeah-turn--fold-tail text yeah-turn-partial-answer-limit)
            :chars (or (plist-get info :delivered-chars) (length text))
            :bytes (or (plist-get info :delivered-bytes)
                       (string-bytes text))))))

(defun yeah-turn--retry (turn reason transport answerer &optional status info)
  "Ask TURN's model, on TRANSPORT with ANSWERER, to try the request again.
The provider dropped it, and it is written into the journal: REASON says
why the request was dropped, and the model is told what happened, and the
question is asked again.

STATUS is the HTTP status of the failure, or nil when the provider never
answered.  INFO carries what the transport reported about the request: a
stall that delivered text before it went silent writes that text into the
journal first, and the transcript of the re-ask carries it in front of the
model, so the retry continues the answer instead of starting it over --
the live turn of 2026-12-08 12:29 wrote its whole self-portrait, went
silent, and the retry repeated the work for 77,973 tokens.

A request that the provider dropped is asked again after the wait of
`yeah-turn-retry-delays' and the machine does not move: it was waiting
for the model, and it waits again.  A provider that is busy is a wait of
its own: the run moves into `blocked-on-rate', and the answer of the
provider moves it back."
  (setf (yeah-turn-retries turn) (1+ (yeah-turn-retries turn)))
  (when-let* ((partial (yeah-turn--partial-answer-info info)))
    (yeah-turn--write turn "partial-answer"
                      (yeah-turn--context
                       turn nil (yeah-turn-turn-event-id turn))
                      :payload (plist-get partial :text)
                      :chars (plist-get partial :chars)
                      :bytes (plist-get partial :bytes)))
  (apply #'yeah-turn--write turn "retry" (yeah-turn--context turn)
         :payload (yeah-turn--reason-text reason)
         (let ((model (and (listp info) (plist-get info :yeah-model))))
           (when (and (stringp model) (not (string-empty-p model)))
             (list :model model))))
  (when (and status (memq status yeah-turn--busy-statuses))
    (yeah-turn--tick turn 'rate-blocked))
  (yeah-turn--ask-after turn (yeah-turn--retry-delay turn)
                         transport answerer))

(defun yeah-turn--fallback-model (turn)
  "Return the model TURN falls back to when its backend stays silent, or nil.
The walk visits every backend once: a model this run already tried is
never asked again, and a run out of untried backends answers nil.
The model in force names the backend that failed -- the name the
transport reported, or the override of the walk when it reported
none -- and the model nobody gave the run answers for a run that has
not asked yet."
  (let* ((from (or (yeah-turn-model-override turn)
                   (yeah-turn-request-model turn)
                   (yeah-model-default)))
         (tried (yeah-turn-models-tried turn))
         (backends (yeah-turn-backends-tried turn))
         (exhausted (yeah-turn-backends-exhausted turn))
         (override (yeah-turn-model-override turn)))
    (cl-find-if
     (lambda (candidate)
       (and (stringp candidate)
            (not (member candidate tried))
            (not (equal candidate from))
            (not (equal candidate override))
             ;; The walk visits backends, not names: two names of one
             ;; account are one backend, and an account and the backend
             ;; of the service are two.  A backend the run already asked
             ;; is not a fallback, whatever name of it is still untried.
             (let ((key (yeah-model-backend-key candidate)))
               (and (not (member key backends))
                    (not (member key exhausted))
                    (yeah-model-other-backend-p candidate from)))))
     (yeah-model-names))))

(defun yeah-turn--fall-back (turn reason transport answerer &optional info)
  "Ask the rest of TURN on the model of another backend, after REASON.
TRANSPORT and ANSWERER carry the run.  The budget of the retries of the
backend that failed is spent; the run writes what it did into the journal,
  asks the rest of its question on the fallback, and the fallback holds for
  the rest of the run -- the model of the session answers again only for the
  runs that come after this one.  INFO is the report of the failed request:
  an answer it delivered is journaled as the retry journals it, so the
  fallback continues the answer too."
  (let* ((from (or (yeah-turn-model-override turn)
                   (yeah-turn-request-model turn)
                   (yeah-model-default)))
         (from-backend (yeah-model-backend-key from))
        ;; The model that failed joins the tried set before the next
        ;; candidate is picked: the walk visits every backend once.
        (to (progn
              (cl-pushnew from (yeah-turn-models-tried turn) :test #'equal)
              (cl-pushnew from-backend (yeah-turn-backends-tried turn)
                          :test #'equal)
              ;; A spent quota closes the circuit of that backend for the
              ;; rest of the run: the live session of 2026-12-30 asked
              ;; the same spent account three times under three names.
              (when (yeah-turn--quota-failure-p info)
                (cl-pushnew from-backend
                            (yeah-turn-backends-exhausted turn)
                            :test #'equal))
              (yeah-turn--fallback-model turn))))
    (if (not to)
        ;; No backend is left to ask: the run stops with the provider's
        ;; own words, and the circuit breaker says why the walk is closed.
        (progn
          (yeah-turn--fail turn (format "%s" reason)
                           (yeah-turn--failure-class info))
          nil)
      (setf (yeah-turn-model-override turn) to
            (yeah-turn-retries turn) 0)
      (when-let* ((partial (yeah-turn--partial-answer-info info)))
        (yeah-turn--write turn "partial-answer"
                          (yeah-turn--context
                           turn nil (yeah-turn-turn-event-id turn))
                          :payload (plist-get partial :text)
                          :chars (plist-get partial :chars)
                          :bytes (plist-get partial :bytes)))
      (let ((failure (and (listp info) (plist-get info :yeah-failure))))
        (apply #'yeah-turn--write
               turn "model-fallback"
               (yeah-turn--context turn)
               (append
                (list :from from :to to
                      :reason (yeah-turn--reason-text reason))
                (and failure
                     (list :failure (yeah-turn--failure-name failure))))))
      (yeah-turn--ask-after turn (car (last yeah-turn-retry-delays))
                            transport answerer))))

;;;; The state of the turn and its journal

(defun yeah-turn--mark-done (turn)
  "Mark TURN done and notify exactly once.
The state of the turn is not touched here: a state of the run comes from the
table of the machine and from nothing else (wave 77).
The boundary of the turn is in the journal: a reader of the log sees where
the run ended and what it cost, without summing records by hand."
  ;; The fold flushes before the boundary: the tail of the road belongs
  ;; to the run that thought it, not to the record that ends it.
  (yeah-turn--flush-reasoning turn)
  (let ((first-done (not (yeah-turn-done turn))))
    (setf (yeah-turn-done turn) t)
    (when first-done
      (yeah-turn--write
       turn "turn-end"
       (yeah-turn--context turn)
       :turn_id (format "%s-turn-%d" (yeah-turn-id turn)
                        (max 1 (yeah-turn-turns turn)))
       ;; The state travels as its name: a symbol is not JSON, and a
       ;; record that JSON cannot write becomes a stand-in (wave 45).
       :state (let ((state (yeah-turn-state turn)))
                (if (symbolp state) (symbol-name state) state)))
      (yeah-turn--write
       turn "usage-summary"
       (yeah-turn--context turn)
       :turn_id (format "%s-turn-%d" (yeah-turn-id turn)
                        (max 1 (yeah-turn-turns turn)))
       :input (yeah-turn-input-tokens turn)
       :output (yeah-turn-output-tokens turn)
       ;; The model that answered is named.  The transport reports the
       ;; model of the request, and that name answers for a session whose
       ;; model travels a route: the global model of the service is the
       ;; last resort, not the first -- the sessions of 2026-12-05 ran on
       ;; glm/glm-5.3 and their summaries named a provider the accounts
       ;; answered them.  A run without a transport that reports a model
       ;; falls back to the model in force, and the child of the fixed
       ;; point of 2026-12-03 carried `nil' where its model should be.
       :model (or (yeah-turn-request-model turn)
                  (yeah-model-current)
                  (and (boundp 'gptel-model)
                       (symbolp gptel-model)
                       (symbol-name gptel-model))))))
  (when-let* ((timer (yeah-turn-deadline-timer turn)))
    (cancel-timer timer)
    (setf (yeah-turn-deadline-timer turn) nil))
  ;; A question that is still waiting for its answer ends with the run:
  ;; an answer that arrives after this is ignored.
  (dolist (close (yeah-turn-settlements turn))
    (funcall close))
  (setf (yeah-turn-settlements turn) nil)
  ;; A job of the run does not outlive the run: the run is over, and nobody
  ;; reads the job any more.  This is what makes a job that outlives the
  ;; call of its command safe: the call of the command is answered with the
  ;; handle of the job, and the run that started the job stops it when the
  ;; run ends.
  (when (yeah-turn-id turn)
    (yeah-process-cancel-run (yeah-turn-id turn)))
  (unless (yeah-turn-done-notified turn)
    (setf (yeah-turn-done-notified turn) t)
    (when (functionp (yeah-turn-on-done turn))
      (funcall (yeah-turn-on-done turn) turn))))

(defun yeah-turn--tool-name (tool)
  "Return the name of the gptel-shaped TOOL."
  (cond ((and (fboundp 'gptel-tool-name) (gptel-tool-p tool))
         (gptel-tool-name tool))
        ((plist-get tool :name) (plist-get tool :name))
        (t (signal 'user-error
                   (list (format "yeah-turn: cannot read the name of a tool: %S"
                                 tool))))))

(defun yeah-turn--outside-directory-p (directory)
  "Return non-nil when DIRECTORY names a place outside the project.
A nil or empty DIRECTORY names no place: the call runs where the session
runs, and that place is the project."
  (and (stringp directory)
       (not (string-empty-p directory))
       (not (file-in-directory-p (expand-file-name directory)
                                 (yeah-perm--project-root)))))

(defun yeah-turn--resource (name args)
  "Return the resource of a call of NAME with ARGS as the rules match it.
The resource is the thing a rule is about, and a grant remembers the
thing and not the words of one call:

  * a call that names a path is about that file, and the resource is
    the path: the rules match a read or an edit by the file;
  * a call that names a directory outside the project is about what its
    tool touches at that place, and the resource is the name the tool
    declares and the directory;
  * every other call is about what its tool says it touches, and the
    resource is the name the tool declares: the shell it runs in, the
    repository it writes into;
  * a tool that declares no resource keeps the oldest meaning: the first
    argument when it is a string, the printed arguments otherwise.

The phone walk of 2026-12-24: the answer `always' for Bash was written
on the text of one command -- the first argument of `bash' is the
command -- and the next command was another resource and asked again."
  (let* ((named (yeah-tools-named-args name args))
         (path (plist-get named :path))
         (directory (plist-get named :directory))
         (declared (yeah-tools-resource (yeah-tools-get name))))
    (cond
     ((and (stringp path) (not (string-empty-p path))) path)
     ((not declared)
      (or (and (listp args) (stringp (car args)) (car args))
          (format "%S" args)))
     ((yeah-turn--outside-directory-p directory)
      (concat declared ":" (file-name-as-directory (expand-file-name directory))))
     (t declared))))

(defvar yeah-turn--failing nil
  "Non-nil while a turn records a failure.
A tick that fails calls `yeah-turn--fail', and that function must not
call the tick again: a failure that fails to fail would never end.")

(defun yeah-turn--set-state (turn state)
  "Set the state of TURN to STATE and record it in the history of the run.
Every move of the machine goes through here, so that the history of the
run holds the states it has really been in."
  (setf (yeah-turn-state turn) state)
  (setf (yeah-turn-states turn)
        (append (yeah-turn-states turn) (list state)))
  state)

(defun yeah-turn--tick (turn label)
  "Move TURN on LABEL and record the state it moved to.
Return the new state.  A transition that the machine does not have is a
bug in the turn, and the run stops with that reason."
  (let ((from (yeah-turn-state turn)))
    (condition-case err
        (let ((to (yeah-loop-tick from label)))
          (yeah-turn--set-state turn to)
          to)
      (user-error
       (unless yeah-turn--failing
         (yeah-turn--fail turn (error-message-string err)))
       (yeah-turn-state turn)))))

(defun yeah-turn--context (turn &optional tool-call-id parent-event-id)
  "Return explicit journal correlation for TURN and its current model turn.
TOOL-CALL-ID names the call the correlation belongs to and PARENT-EVENT-ID
the event it hangs from; each is left out when there is none."
  (append
   (list :run_id (yeah-turn-id turn)
         :turn_id (format "%s-turn-%d" (yeah-turn-id turn)
                          (max 1 (yeah-turn-turns turn))))
   (when tool-call-id
     (list :tool_call_id tool-call-id))
   (when parent-event-id
     (list :parent_event_id parent-event-id))))

(defun yeah-turn--write (turn type context &rest fields)
  "Write TYPE with FIELDS and explicit CONTEXT for TURN."
  (apply #'yeah-events-write-with-context
         (yeah-turn-session turn) type context fields))

(defconst yeah-turn--reason-limit 2000
  "Maximum number of characters of a failure reason written into the journal.")

(defcustom yeah-turn-reasoning-limit 8192
  "Maximum number of characters of one reasoning record.
The reasoning of the model is the road to the answer, and a client that
shows Thinking renders it: the record keeps the road whole up to this
bound and names what it cut.  The bound of a failure reason stays its
own -- a failure may carry a whole conversation, and a thought does
not."
  :type 'integer
  :group 'yeah)

(defun yeah-turn--reason-text (reason)
  "Return REASON as text that fits into the journal.
A request that the provider refused carries its whole conversation in it,
and one record of the journal must not carry a conversation: the fields that
name the failure are kept, and the text is cut at `yeah-turn--reason-limit'."
  (let ((text
         (cond
          ((stringp reason) reason)
          ((and (listp reason) (plist-get reason :error))
           (format "%S" (plist-get reason :error)))
          ((and (listp reason)
                (or (plist-get reason :status) (plist-get reason :http-status)))
           (mapconcat (lambda (key)
                        (let ((value (plist-get reason key)))
                          (when value
                            (format "%s %S" (substring (symbol-name key) 1) value))))
                      '(:uuid :status :http-status :tool-pending)
                      " "))
          (t (format "%S" reason)))))
    (if (> (length text) yeah-turn--reason-limit)
        (concat (substring text 0 yeah-turn--reason-limit)
                (format "… [%d characters more]"
                        (- (length text) yeah-turn--reason-limit)))
      text)))

;;;; Failure

(defun yeah-turn--fail (turn reason &optional failure)
  "Stop TURN because of REASON, and say why in the log.
FAILURE, when non-nil, is the structured failure class of the provider;
the journal carries its name beside the bounded reason.
The reason that goes into the log is bounded: the answer of a provider that
refused a request holds the whole conversation of the run, and the journal
keeps records, not conversations."
  (let ((text (yeah-turn--reason-text reason)))
    (unless (or yeah-turn--failing
                (memq (yeah-turn-state turn) '(completed failed interrupted)))
      (let ((yeah-turn--failing t))
        ;; The failure is a transition of the machine like any other one:
        ;; the table has an `error' edge from every state that is not
        ;; terminal.
        (yeah-turn--tick turn 'error)))
    (unless (memq (yeah-turn-state turn) '(completed failed interrupted))
      ;; The machine has no `error' edge from here, which means that the
      ;; table is broken.  The run ends anyway, and the state is set
      ;; without the machine, because the machine is what failed.
      (yeah-turn--set-state turn 'failed))
    (setf (yeah-turn-error turn) text)
    (yeah-turn--mark-done turn)
    (when (yeah-turn-session turn)
      (apply #'yeah-turn--write
             turn "error"
             (yeah-turn--context turn nil (yeah-turn-turn-event-id turn))
             (append
              (list :payload text)
              (and failure
                   (list :failure (yeah-turn--failure-name failure))))))
    text))

;;;; Permission: asking and answering

(defun yeah-turn-resume-permission (turn request-id decision)
  "Answer the deferred permission request REQUEST-ID of TURN with DECISION.
The first answer wins; a cancelled turn ignores a late answer."
  (when-let* ((resume (gethash request-id (yeah-turn-pending-permissions turn))))
    (remhash request-id (yeah-turn-pending-permissions turn))
    (unless (yeah-turn-done turn)
      ;; The run stops waiting for the person before the tool of the answer
      ;; runs: a tool that settles at once settles into `awaiting-tool'.
      (when (zerop (hash-table-count (yeah-turn-pending-permissions turn)))
        (yeah-turn--tick turn (if (plist-get decision :timeout)
                                  'timeout
                                'answer)))
      (funcall resume decision))))

(defun yeah-turn--fresh-permission-id (turn)
  "Return a fresh id, unique within TURN, for a deferred question."
  (cl-incf (yeah-turn-permissions turn))
  (format "%s-perm-%d" (yeah-turn-id turn) (yeah-turn-permissions turn)))

(defun yeah-turn--decision-of (decision name)
  "Return the (EFFECT DETAIL REPLY SCOPE) of DECISION about the tool NAME.
A decision that defers is a deferral; a decision that allows says why it
needed no question; every other decision is a refusal that says why.
SCOPE is the scope the answer named, or nil when it named none."
  (if (plist-get decision :defer)
      (list "defer" (plist-get decision :defer) nil nil)
    (if (eq (plist-get decision :effect) :allow)
        (list "allow" (plist-get decision :reason)
              (plist-get decision :reply)
              (plist-get decision :scope)
              (plist-get decision :auto))
      (list "deny" (or (plist-get decision :reason)
                       (format "the rules say %s" name))
            nil nil))))

(defun yeah-turn--decide (turn slot answerer)
  "Ask ANSWERER, for TURN, whether the tool of SLOT may run.
Return (EFFECT DETAIL REPLY SCOPE): EFFECT is allow, deny or defer;
DETAIL is the reason of the decision -- the question that waits for the
person when the effect is defer; REPLY is what the person answered:
:once, :session, :project, :global or :reject; and SCOPE is the scope
the answer named.

An answerer marked by `yeah-approval-async' answers later: the effect is
defer and the detail is the id of the question that waits."
  (let ((name (plist-get slot :name))
        (spec (plist-get slot :spec)))
    (cond
     ((null spec)
      (list "deny" (format "there is no tool named %s" name) nil nil))
     ((or (equal name "finish") (equal name "handoff"))
      (list "allow" nil nil nil))
     ((yeah-approval-async-answerer-p answerer)
      (yeah-turn--ask-later turn slot answerer))
     (t
      (yeah-turn--decision-of
       (funcall answerer
                (yeah-approval-request
                 name (plist-get slot :resource)
                 (plist-get slot :args)
                 (plist-get slot :tool-call-id)))
       name)))))

(defun yeah-turn--write-decision (turn slot effect reply reason &optional parent scope)
  "Write the permission decision of SLOT into the log of TURN and return its id.
EFFECT is allow, deny or defer; REPLY is what the person answered,
REASON the reason of the decision and SCOPE the scope the answer named.
PARENT is the event the decision
belongs to; it is the permission request unless the decision answers an
earlier deferral."
  (apply #'yeah-turn--write
         turn "permission-decision"
         (yeah-turn--context
          turn (plist-get slot :tool-call-id)
          (or parent (plist-get slot :permission-request-event-id)))
         (yeah-turn--decision-fields
          (plist-get slot :name)
          (plist-get slot :resource)
          effect reply reason scope)))

(defun yeah-turn--write-permission-request (turn slot)
  "Write the permission request of SLOT into the journal of TURN.
Return the id of the request record.  The asynchronous resolver calls
the answerer only after this record exists: a question cannot run
ahead of its own audit trail (wave i116)."
  (yeah-turn--write
   turn "permission-request"
   (yeah-turn--context
    turn (plist-get slot :tool-call-id)
    (plist-get slot :request-event-id))
   :action (plist-get slot :name)
   :resource (plist-get slot :resource)
   :arguments (yeah-mask-text
               (yeah-turn--arguments
                (plist-get slot :args)))))

(defun yeah-turn--ask-later (turn slot answerer)
  "Ask the deferred ANSWERER whether the tool of SLOT may run in TURN.
The answer arrives whenever it arrives: the question waits under a fresh
id and the tool waits with it.  The request is journaled before the
resolver hands the question to the answerer.  Return the deferral of
the question."
  (let ((request-id (yeah-turn--fresh-permission-id turn))
        (answer nil)
        (resume nil))
    ;; The request precedes the call of the answerer.  An immediate
    ;; answer therefore also finds the request; a delayed answer cannot
    ;; open a window in which work was asked for without a record.
    (plist-put slot :permission-request-event-id
               (yeah-turn--write-permission-request turn slot))
    (push (yeah-approval-resolve
           answerer
           (yeah-approval-request
            (plist-get slot :name)
            (plist-get slot :resource)
            (plist-get slot :args)
            (plist-get slot :tool-call-id))
           (lambda (decision)
             (if resume
                 (funcall resume decision)
               (setq answer decision))))
          (yeah-turn-settlements turn))
    (if answer
        ;; The answer arrived while the request was being prepared: it is
        ;; an ordinary answer, not a deferral.
        (yeah-turn--decision-of answer (plist-get slot :name))
      (progn
        (setq resume
              (lambda (decision)
                (yeah-turn-resume-permission turn request-id decision)))
        (list "defer" request-id nil nil)))))

(defun yeah-turn--answer-permission (turn slot decision)
  "Answer the deferred question of SLOT in TURN with DECISION.
The first answer wins: the decision is written into the log, and the tool
runs only when the answer allows it.  An answer that comes after the turn
ended is ignored, and an answer that is not a decision is a refusal."
  (unless (or (yeah-turn-done turn) (plist-get slot :answered))
    (unless (and (listp decision)
                 (or (plist-get decision :effect) (plist-get decision :defer)))
      (setq decision (list :effect :deny :reply :reject
                           :reason "the answer is not a decision")))
    (when (plist-get decision :defer)
      ;; The question waits again, but nobody is left to answer it.
      (setq decision (list :effect :deny :reply :reject
                           :reason "the question was deferred again")))
    (setf (plist-get slot :answered) t)
    (setf (plist-get slot :answer) decision)
    (yeah-turn--write-decision
     turn slot
     (if (eq (plist-get decision :effect) :allow) "allow" "deny")
     (plist-get decision :reply)
     (plist-get decision :reason)
     (plist-get slot :decision-event-id)
     (plist-get decision :scope))
    (when-let* ((done (plist-get slot :continuation)))
      (yeah-turn--run-or-refuse turn slot done decision))))

(defun yeah-turn--run-or-refuse (turn slot done decision)
  "Run the tool of SLOT in TURN when DECISION is an allow, else refuse it.
DONE is the continuation of the tool call.
The session of the turn is bound while the tool runs: a tool that acts on
the world of the run writes into the journal of this run and not into the
journal of another one.  The registry of the turn is bound too: a tool
that waits for the answer of the person runs after the batch that asked
the question has ended, and the tools of the session must be there when
it runs."
  (unless (yeah-turn-done turn)
    (if (eq (plist-get decision :effect) :allow)
        (yeah-tools-with-registry (yeah-turn-tools-registry turn)
          (yeah-session-with (yeah-turn-session turn)
            (yeah-turn--dispatch-guarded slot done)))
      (funcall done
               (yeah-result-error
                (or (plist-get decision :reason)
                    "the person refused"))))))

;;;; Dispatch guards

(defun yeah-turn--dispatch-guarded (slot done)
  "Dispatch the tool of SLOT and settle DONE with the failure when it fails.
A deferred call is dispatched when the person answered, and that moment lies
outside the handler of the scheduler: a failure of the dispatch would escape
the turn, the call would stay unsettled, and only the timer of the scheduler
would close it — with a failure that names the wrong reason.  The refusal of
the registry, namely the arguments that do not fit the declaration of the
tool, must reach the model the way it reaches it when no person was asked."
  (condition-case err
      (yeah-tools-dispatch (plist-get slot :name) (plist-get slot :args) done)
    (error
     (funcall done (yeah-result-error
                    (format "Error: %s" (error-message-string err)))))))

(defun yeah-turn--prepare-slot (turn index call)
  "Prepare the slot of CALL at INDEX for TURN and write its request into the log.
The question is not asked here: the request is in the log before anyone is
asked, so that an answer which comes later still finds it there.  The
returned slot owns stable ids shared by request, permission and tool-end.
ANSWERER is whose answer the decision of the slot carries."
  (let* ((name (yeah-turn--tool-name (nth 0 call)))
         (args (nth 1 call))
         (spec (yeah-tools-get name))
         (kind (yeah-tools-kind name))
         (named-args (yeah-tools-named-args name args))
         (resource (if (equal name "finish")
                       "the run"
                     (yeah-turn--resource name args)))
         (tool-call-id (format "%s-call-%d" (yeah-turn-id turn)
                               (+ (yeah-turn-calls turn) index 1)))
         (request-event-id
          (yeah-turn--write turn "tool-request"
                            (yeah-turn--context
                             turn tool-call-id (yeah-turn-turn-event-id turn))
                            :tool name :args (format "%S" (yeah-mask-value args))
                            :kind kind
                            :named_args (yeah-mask-value named-args)))
         (slot (list :index index :name name :args args :spec spec
                     :kind kind
                     :resource resource :tool-call-id tool-call-id
                     :request-event-id request-event-id
                     :answered nil :answer nil :continuation nil)))
    (plist-put slot :resume
               (lambda (decision)
                 (yeah-turn--answer-permission turn slot decision)))
    slot))

(defun yeah-turn--prepare (turn answerer index call)
  "Prepare CALL at INDEX for TURN.
The request is written into the log before the question is asked, so that
an answer which comes later still finds the request there.  The returned
slot owns stable ids shared by request, permission and tool-end.
ANSWERER answers the question of the slot when it is asked."
  (let* ((slot (yeah-turn--prepare-slot turn index call))
         (decision (yeah-turn--decide turn slot answerer))
         (effect (nth 0 decision))
         (detail (nth 1 decision))
         (reply (nth 2 decision))
         (scope (nth 3 decision))
         (auto (nth 4 decision))
         (permission-request
          (lambda ()
            (or (plist-get slot :permission-request-event-id)
                (let ((request-id
                       (yeah-turn--write-permission-request turn slot)))
                  (plist-put slot :permission-request-event-id request-id)
                  request-id)))))
    (cond
     ;; The question waits for an answer.  The asynchronous request was
     ;; written before the resolver called the answerer: register the
     ;; waiter, then journal the deferral, so one question owns one
     ;; request record.
     ((equal "defer" effect)
      (puthash detail (plist-get slot :resume)
               (yeah-turn-pending-permissions turn))
      (when (eq (yeah-turn-state turn) 'awaiting-tool)
        (yeah-turn--tick turn 'permission-ask))
      (let ((request-id (funcall permission-request)))
        (plist-put slot :decision-event-id
                   (yeah-turn--write-decision
                    turn slot "defer" nil nil request-id nil))
        (plist-put slot :deferred detail)))
     ;; The rules allowed and nobody was asked: one record answers for
     ;; the pair -- the live session of 2026-12-09 wrote 141 pairs of
     ;; permission records for zero refusals, and the pair said the
     ;; same thing twice.
     ((and (equal "allow" effect) auto)
      (plist-put slot :decision-event-id
                 (yeah-turn--write
                  turn "permission-auto"
                  (yeah-turn--context
                   turn (plist-get slot :tool-call-id)
                   (plist-get slot :request-event-id))
                  :action (plist-get slot :name)
                  :resource (plist-get slot :resource)
                  :effect "allow"
                  :scope scope
                  ;; DETAIL is the reason the decision names; the
                  ;; decision here is the positional list of
                  ;; `yeah-turn--decide', and a plist lookup in it
                  ;; found nothing -- the record said that the rules
                  ;; allowed and never said which rule (the walk of
                  ;; 2026-12-24).
                  :reason detail))
      (plist-put slot :refused nil)
      (plist-put slot :deferred nil))
     (t
      ;; A deny, or an allow the person answered: the asynchronous path
      ;; already owns its request; a synchronous question writes the
      ;; request beside its answer as the pair.
      (let ((request-id (funcall permission-request)))
        (plist-put slot :decision-event-id
                   (yeah-turn--write-decision
                    turn slot effect reply
                    (and (not (equal "defer" effect)) detail)
                    request-id scope))
        (plist-put slot :refused (and (equal "deny" effect) detail))
        (plist-put slot :deferred nil)
        (when (plist-get slot :refused)
          ;; The call was refused.  The budget of the refusals counts the
          ;; distinct tools: a repeat of a refused tool costs the stronger
          ;; word and not a second refusal -- the live session of
          ;; 2026-12-03 spent three of its five refusals on todo_add in
          ;; one batch, and none of them taught it anything new.
          (let ((name (plist-get slot :name))
                (repeated (member (plist-get slot :name)
                                  (yeah-turn-refused-tools turn))))
            (if repeated
                (plist-put slot :refused
                           (format "the tool %s was refused again: %s"
                                   name (plist-get slot :refused)))
              (push name (yeah-turn-refused-tools turn))
              (cl-incf (yeah-turn-refusals turn)))
            (setf (yeah-turn-last-refusal turn)
                  (list :tool name
                        :reason (plist-get slot :refused))))))))
    slot))

;;;; The calls of the model: identity and acceptance

(defun yeah-turn--arguments (args)
  "Return the JSON-safe form of the ARGS of a tool call."
  (apply #'vector (mapcar #'yeah-result-json-safe args)))

(defun yeah-turn--reply-name (reply)
  "Return the journal name of the answer REPLY.
The journal is JSON: a keyword or a symbol becomes its name."
  (cond ((null reply) nil)
        ((stringp reply) reply)
        ((symbolp reply) (symbol-name reply))
        (t (format "%S" reply))))

(defun yeah-turn--decision-fields (name resource effect reply reason &optional scope)
  "Return the fields of the permission decision of a call.
NAME is the action, RESOURCE the resource and EFFECT the effect of the
decision; REPLY is the answer of the person, REASON the reason of the
decision and SCOPE the scope the answer named; the last two are left out
when there is nothing to say."
  (let ((fields (list :action name :resource resource :effect effect)))
    (when reply (plist-put fields :reply (yeah-turn--reply-name reply)))
    (when reason (plist-put fields :reason reason))
    (when scope (plist-put fields :scope (yeah-perm-scope-name scope)))
    fields))

(defun yeah-turn--call-key (call)
  "Return the key that identifies CALL: its tool and its arguments.
Two calls with the same key ask for the same work; running one of them
twice would repeat a side effect."
  (list (yeah-turn--tool-name (nth 0 call))
        (nth 1 call)))

(defconst yeah-turn--reading-command-regexp
  (concat "^[ 	]*\\(?:sudo[ 	]+\\)?"
          "\\(?:sed\\|awk\\|head\\|tail\\|cat\\|nl\\|tac\\|rev\\|perl\\|grep\\|rg\\)\\(?:[ 	]\\|$\\)")
  "A bash command that reads the content of files instead of doing work.
The `read' tool and the `grep' tool of the kernel exist for exactly
this, and a one-liner through bash asks the provider to come back for
every next range of lines.")

(defconst yeah-turn--python-one-liner-regexp
  "\\(?:^\\|&&\\|||\\|[;|(]\\)[ \t]*\\(?:sudo[ \t]+\\)?python3?[ \t]+\\(?:-\\|<<\\)"
  "A python heredoc or `-c' one-liner, wherever its command word stands.
The live run of 2026-12-16 (session-6-f3babf) read and re-parsed org
files through `cd /tmp/aici && python3 - <<'EOF'' twenty-three times in
a row: the python stood behind the `cd', the guard of the streak read
only the first word of the command, and the streak refused none of the
twenty-three.  A python that runs a script file is work, not reading:
the regexp asks for the `-' or the heredoc after the interpreter, so
`python3 scripts/fixed-point-share' stays a command that does work.")

(defun yeah-turn--bash-command (call)
  "Return the command the bash CALL carries, or nil.
The arguments arrive in the shape the transport sent -- positional
list, plist or a string that holds the list -- and read as the
positional form the registry declares: `yeah-turn--normalize-call-args'
converts them, idempotently (wave i317)."
  (let* ((call (yeah-turn--normalize-call-args call))
         (name (yeah-turn--tool-name (nth 0 call)))
         (args (nth 1 call))
         (first (and (listp args) (car args))))
    (and (equal name "bash") (stringp first) first)))

(defun yeah-turn--reading-command-p (command)
  "Return non-nil when COMMAND is a bash one-liner over file content.
A `python' heredoc or a `-c' one-liner belongs here too: the live run
of 2026-12-08 read the same six lines of a file four times through
`python3 - <<'EOF'' and paid a request for every reading, and the live
run of 2026-12-16 paid twenty-three more through `cd ... && python3 -
<<'EOF'' that the first-word guard could not see."
  (and (stringp command)
       (or (string-match-p yeah-turn--reading-command-regexp command)
           (string-match-p yeah-turn--python-one-liner-regexp command))))

(defun yeah-turn--reading-bash-batch-p (calls)
  "Return non-nil for a batch that is all reading one-liners.
CALLS is the batch the model brought: one bash reading call in it
makes the batch a reading batch."
  (and (consp calls)
       (cl-every (lambda (call)
                   (let ((command (yeah-turn--bash-command call)))
                     (and command (yeah-turn--reading-command-p command))))
                 calls)))

(defconst yeah-turn--git-reading-regexp
  (concat "^[ \t]*\\(?:sudo[ \t]+\\)?git[ \t]+"
          "\\(?:log\\|show\\|diff\\|status\\|rev-parse\\|describe\\|"
          "for-each-ref\\|ls-remote\\|grep\\|blame\\|shortlog\\|reflog\\|"
          "config[ \t]+--get\\)[ \t]")
  "A git command that reads the repository and changes nothing.
The live run of 2026-12-11 asked `git log v0.11.0..HEAD' five times
and `git tag -l --format' four times; both are readings, and every
repeat paid a roundtrip of the provider for an answer the context
already held.  The list holds the subcommands that cannot write; the
forms of `git tag' and plain `git tag' are named by their own rule,
because `git tag' both lists and creates.")

(defconst yeah-turn--git-tag-listing-regexp
  "^[ \t]*\\(?:sudo[ \t]+\\)?git[ \t]+tag\\(?:[ \t]+\\(?:-l\\|--list\\|--sort\\|--format\\|-n[0-9]*\\)\\)*[ \t]*\\'"
  "A `git tag' command that lists tags and creates none.
`git tag -a v1' creates a tag and `git tag -l' lists them; the guard
refuses only the listing, because a repeat of the creating form has an
effect that may differ.")

(defun yeah-turn--git-reading-command-p (command)
  "Return non-nil when COMMAND is a git reading.
The command reads the repository or its refs and changes nothing."
  (and (stringp command)
       (or (string-match-p yeah-turn--git-reading-regexp command)
           (string-match-p yeah-turn--git-tag-listing-regexp command))))

(defun yeah-turn--settled-reading-p (command)
  "Return non-nil when COMMAND cannot have changed the world.
A file-reading one-liner and a git reading qualify here; a command of
another shape may write, and a repeat of it stays a new question."
  (or (yeah-turn--reading-command-p command)
      (yeah-turn--git-reading-command-p command)))

(defun yeah-turn--bash-command-of-slot (slot)
  "Return the command of the bash call of SLOT, or nil."
  (and (equal "bash" (plist-get slot :name))
       (let ((args (plist-get slot :args)))
         (and (listp args) (stringp (car args)) (car args)))))

(defconst yeah-turn--read-only-kinds
  '("read" "search" "fetch")
  "The kinds of a tool that cannot change the world.
A tool of another kind may write, and the narration nudge names a tool: a
nudge that asks the model to write is a write.  The live run of 2026-12-01
was nudged to call the tool of the edit in a task of reading, and the model
spent eight minutes on the defect it had found and edited the repository of
the person.")

(defun yeah-turn--note-settled-call (turn slot)
  "Note in TURN the settled call of SLOT.
A call of a writing kind and a bash command that is not a reading
count as mutations: the world may have changed.  A reading bash
command is remembered with the mutations of its moment, so a repeat
with no mutation in between is a question the context already
answered."
  (let ((command (yeah-turn--bash-command-of-slot slot)))
    (cond
     ((and command (yeah-turn--settled-reading-p command))
      (when (> yeah-turn-bash-answer-memory 0)
        (setf (yeah-turn-bash-answers turn)
              (seq-take (cons (cons command (yeah-turn-mutating-calls turn))
                              (cl-remove command (yeah-turn-bash-answers turn)
                                         :test #'equal :key #'car))
                        yeah-turn-bash-answer-memory))))
     ((or command
          (not (member (plist-get slot :kind)
                       yeah-turn--read-only-kinds)))
      (cl-incf (yeah-turn-mutating-calls turn))))))

(defun yeah-turn--note-write-drought (turn slot)
  "Feed the write-drought counters of TURN from the settled SLOT.
The classification mirrors `yeah-turn--note-settled-call': a reading
bash command and a call of a read-only kind feed the drought; anything
that may have changed the world resets it and reopens the demand."
  (let ((command (yeah-turn--bash-command-of-slot slot)))
    (cond
     ((and command (yeah-turn--settled-reading-p command))
      (cl-incf (yeah-turn-read-since-write turn)))
     ((or command
          (not (member (plist-get slot :kind)
                       yeah-turn--read-only-kinds)))
      (setf (yeah-turn-read-since-write turn) 0
            (yeah-turn-write-drought-flagged turn) nil))
     (t
      (cl-incf (yeah-turn-read-since-write turn))))))

(defun yeah-turn--write-drought-line (turn)
  "Return the write-drought demand of TURN, once per drought.
When the run crossed `yeah-turn-write-drought-requests' reads since
its last write and this drought was not flagged yet, flag it, write
the demand as a nudge, and return the text the next result carries.
nil when there is no drought to name.  Control: removing the threshold
check reds the drought test of the unit suite."
  (when (and (>= (yeah-turn-read-since-write turn)
                 yeah-turn-write-drought-requests)
             (not (yeah-turn-write-drought-flagged turn)))
    (setf (yeah-turn-write-drought-flagged turn) t)
    (cl-incf (yeah-turn-drought-count turn))
    (let ((text (if (>= (yeah-turn-drought-count turn) 2)
                    ;; The same demand was read and ignored: the second
                    ;; identical drought escalates to the demand the
                    ;; budget rides -- the silence after it is answered
                    ;; with the handoff road (the live session of
                    ;; 2026-12-18, session-10-116ad, read the drought
                    ;; line three times and changed its behavior only
                    ;; when the budget arrived).
                    (format "You have made %d reading calls since your last write, and this demand was already given: no more reads without a write.  Call `handoff' now with the exact next step (`next_step', 1024 characters at most) and the compact state the next run continues from -- the reads without a write pay the budget of the run."
                            (yeah-turn-read-since-write turn))
                  (format "You have made %d reading calls since your last write: make a minimal write now -- a skeleton file and a commit -- or call `handoff' with the state as it stands."
                          (yeah-turn-read-since-write turn)))))
      (yeah-turn--write
       turn "nudge"
       (yeah-turn--context
        turn nil (yeah-turn-turn-event-id turn))
       :payload text)
      text)))

(defun yeah-turn--settled-repeat-p (turn calls)
  "Return non-nil when the batch asks a command TURN answered already.
CALLS are the calls the model asks for now: the repeat is exact, the
command cannot have changed the world, and no mutating call of the run
happened between the answer and the question -- the world is what it
was, and the answer is in the context of the model."
  (and (> yeah-turn-bash-answer-memory 0)
       (cl-some
        (lambda (call)
          (let* ((command (yeah-turn--bash-command call))
                 (answer (and command
                             (yeah-turn--settled-reading-p command)
                             (assoc command (yeah-turn-bash-answers turn)))))
            (and answer
                 (= (cdr answer) (yeah-turn-mutating-calls turn)))))
        calls)))

(defun yeah-turn--note-reading-streak (turn calls)
  "Track in TURN the run of consecutive reading bash batches.
CALLS is the batch just taken: a batch whose calls are all reading
one-liners grows the streak by its size, and a batch with any other
call starts it over.  The guard of the run reads the streak in
`yeah-turn--take-calls'."
  (if (yeah-turn--reading-bash-batch-p calls)
      (cl-incf (yeah-turn-bash-read-streak turn) (length calls))
    (setf (yeah-turn-bash-read-streak turn) 0)))

(defun yeah-turn--micro-loop-p (turn calls)
  "Return non-nil when the batch the model brought is over the streak.
CALLS is that batch: the streak of TURN notes it first, so a caller
that refuses on this answer starts its next count from zero."
  (yeah-turn--note-reading-streak turn calls)
  (>= (yeah-turn-bash-read-streak turn) yeah-turn-bash-read-limit))

(defun yeah-turn--accept-calls (turn calls)
  "Accept into TURN the batch that the model brought.
Return the part of CALLS that is not running yet.
A call that already runs or already waits to run is dropped: the model
said it twice, and the second saying changes nothing.  The drop is in the
journal, so that a reader of the log can tell a repeated decision from a
decision that never came."
  (let (new)
    (dolist (call calls)
      (let ((key (yeah-turn--call-key call))
            (accepted nil))
        (unless (cl-member key (yeah-turn-active-keys turn) :test #'equal)
          (setq accepted t)
          (push call new)
          (push key (yeah-turn-active-keys turn)))
        ;; The model said the same thing twice.  The tool runs once, and the
        ;; second saying is in the log: a reader of the log must be able to
        ;; tell it from a decision that never came.
        (unless accepted
          (yeah-turn--note-drop turn call))))
    (nreverse new)))

(defun yeah-turn--note-drop (turn call)
  "Write into the log of TURN that CALL was dropped as a repeat.
The arguments are the arguments of the call that runs, and they are written
in the form the request of that call was written, so that a reader of the
journal matches the drop with the request it refuses."
  (when (yeah-turn-session turn)
    (let* ((name (yeah-turn--tool-name (nth 0 call)))
           (args (nth 1 call)))
      (yeah-turn--write turn "tool-dropped"
                        (yeah-turn--context
                         turn nil (yeah-turn-turn-event-id turn))
                        :tool name
                        :reason "the same call is already running"
                        :args (format "%S" args)))))

(defun yeah-turn--release-calls (turn calls)
  "Forget in TURN the keys that the settled batch held.
CALLS may run again once their keys are gone."
  (dolist (call calls)
    (let ((key (yeah-turn--call-key call)))
      (setf (yeah-turn-active-keys turn)
            (cl-delete key (yeah-turn-active-keys turn) :test #'equal)))))

;;;; Results, budgets and refusal

(defun yeah-turn--take-results (turn)
  "Return the batches of TURN that have settled, and forget them."
  (let ((batches (reverse (yeah-turn-pending-results turn))))
    (setf (yeah-turn-pending-results turn) nil)
    batches))

(defun yeah-turn--response-bound ()
  "Return the bound of one response the turn refuses a cut at, or nil.
The bound is `yeah-gptel-max-response-tokens' of the transport.  The
turn does not require the transport -- the transport is handed in, and
the turn does not know how the model is reached -- so the knob is read
only when it exists.  Zero and negatives are no bound."
  (let ((bound (and (boundp 'yeah-gptel-max-response-tokens)
                    yeah-gptel-max-response-tokens)))
    (and (integerp bound) (> bound 0) bound)))

(defun yeah-turn--response-cut-p (turn)
  "Return the bound when the last response of TURN was cut, nil otherwise.
The word of the provider comes first: the transport read the finish
reason of the answer off the info the callback carried (wave i354),
and \"length\" is the word of a cut response while \"stop\" or
\"tool_calls\" name a whole one.  When the provider named no reason,
the fact is the turn's own `yeah-turn-last-usage' -- the numbers the
usage write already read from the info of the answer (wave i335), not
a scan of the journal: a response whose output reached the bound was
cut, and a cut in the middle may have truncated a call's arguments."
  (let ((bound (yeah-turn--response-bound))
        (reason (yeah-turn-last-stop-reason turn))
        (usage (yeah-turn-last-usage turn))
        output)
    (and bound
         (if (stringp reason)
             (equal reason "length")
           (and (consp usage)
                (numberp (setq output (nth 1 usage)))
                (>= output bound)))
         bound)))

(defun yeah-turn--response-cut-text (tokens bound &optional reason)
  "Return the refusal the model reads when its response reached the bound.
TOKENS is the output the response carried, BOUND is the bound it
reached, REASON the finish reason the provider named when it named
one."
  (format
   "the response was cut by the output bound%s: it carried %d output tokens of the %d bound.  A cut in the middle may have truncated a call's arguments, so the calls of this response are not executed.  Ask again: a fresh response with shorter reasoning, and go to the work itself."
   (if reason
       (format " (the provider named the cut: finish_reason %S)" reason)
     "")
   (or tokens 0)
   bound))

(defun yeah-turn--calls-budget-spent-p (turn calls)
  "Return non-nil when TURN has spent the budget of its tool requests.
The exception is a batch whose CALLS carry `finish': the run is ending, and
the budget of the calls does not stand in the way of the end."
  (and (> (yeah-turn-max-calls turn) 0)
       (>= (yeah-turn-calls turn) (yeah-turn-max-calls turn))
       (not (yeah-turn--batch-carries-exit-p calls))))

(defun yeah-turn--calls-delivery-needed-p (turn calls)
  "Return non-nil when TURN reached the delivery line of its budget.
The budget of the calls keeps its last reserve for the delivery of the
answer (wave i155): work that runs behind the line never leaves the
person an answer, because the budget dies right behind it.  The
exception is a batch whose CALLS carry `finish' or `handoff': the
delivery is exactly what those calls are."
  (let ((reserve (or yeah-turn-calls-delivery-reserve 0)))
    (and (> reserve 0)
         (> (yeah-turn-max-calls turn) 0)
         (>= (yeah-turn-calls turn) (- (yeah-turn-max-calls turn) reserve))
         (not (yeah-turn--batch-carries-exit-p calls)))))

(defun yeah-turn--calls-delivery-text (turn)
  "Return the demand the model sees at the delivery line of TURN.
The demand names the budget of the calls: how many the run has made,
how many it had, and how many of the last ones belong to the
delivery."
  (format "The budget of the calls is nearly spent: the run has made %d calls of %d, and the last %d belong to the delivery.  Work tools are refused; write the answer as your message text and call `finish' now with what you have established, or call `handoff' with the exact next step."
          (yeah-turn-calls turn)
          (yeah-turn-max-calls turn)
          (or yeah-turn-calls-delivery-reserve 0)))

(defun yeah-turn--delivery-reserve (turn)
  "Return the tokens of TURN's output budget reserved for the delivery.
The reserve is the share of the budget the owner decided on, with the
floor of a small budget; a budget that carries no reserve answers zero."
  (let ((budget (yeah-turn-max-output turn))
        (share (max 0 (or yeah-turn-output-delivery-reserve-fraction 0))))
    (cond
     ((<= budget 0) 0)
     ((<= share 0) 0)
     (t (max (or yeah-turn-output-delivery-reserve-floor 0)
             (round (* budget share)))))))

(defun yeah-turn--work-budget (turn)
  "Return the output tokens TURN's work may spend.
The work line is the budget minus the delivery reserve: the tokens
behind the line belong to the delivery of the answer."
  (- (yeah-turn-max-output turn) (yeah-turn--delivery-reserve turn)))

(defun yeah-turn--output-budget-spent-p (turn calls)
  "Return non-nil when TURN has spent the budget of its output tokens.
The tokens are the ones the provider reported for the settled requests of
the run, the same numbers `run-status' names.  The exception is a batch
whose CALLS carry `finish' or `handoff': the run is ending, and the
budget of the output does not stand in the way of the end -- the exit is
exempt unconditionally, whatever the settled tokens, exactly as the
budgets of the calls and of the session ceiling exempt it.  The
delivery reserve protects the delivery from the work behind the work
line, not the exit from the delivery (wave i296)."
  (and (> (yeah-turn-max-output turn) 0)
       ;; The exit of the run is never refused by this budget (wave
       ;; i296).  The live trap of 2026-12-29 measured the exit batch
       ;; against the full budget, so once the delivery itself pushed
       ;; the settled tokens past the cap -- 36671 of 32768 -- the exit
       ;; was refused by the very budget that owes the end its road.
       (not (yeah-turn--batch-carries-exit-p calls))
       ;; The work line: the tokens behind it are the delivery reserve
       ;; the owner decided on, and a work batch stands on the line.
       (>= (yeah-turn-output-tokens turn)
           (yeah-turn--work-budget turn))))

(defun yeah-turn--settlement-spent-p (turn)
  "Return non-nil when the settlement of the handoff applies to TURN.
Two roads tell the model that the budget of the output is spent: the
refusal of a batch on the line of the work, and the warning that rides
the results at the same line.  Both set
`yeah-turn-output-warning-given', and the handoff that follows
settles -- the scan of the paths stands down, an oversized next step
is compacted into a file -- instead of spending the nudges of a run
that cannot fix anything (the live run of 2026-12-26 14:48 paid three
path refusals at 26283 of 32768 tokens because the settlement counted
only the full budget)."
  (or (yeah-turn-output-warning-given turn)
      (yeah-turn--output-budget-spent-p turn nil)))

(defun yeah-turn--kernel-handoff-p (turn calls)
  "Return non-nil when the kernel settles the handoff of TURN itself.
The budget of the output tokens is spent with a work batch in CALLS,
and the checkpoints of the output budget are on: the percent of
`yeah-turn-output-checkpoint-at' lies between zero and one hundred
\(wave i338).  The exit batch of the model is exempt --
`yeah-turn--output-budget-spent-p' answers nil for it -- and a percent
of zero or of one hundred turns the kernel road off: the demand road of
the spent budget stands."
  (and (yeah-turn--output-budget-spent-p turn calls)
       (> (or yeah-turn-output-checkpoint-at 0) 0)
       (< (or yeah-turn-output-checkpoint-at 0) 100)))

(defun yeah-turn--output-warning-p (turn)
  "Return non-nil when TURN should warn the model of its output budget.
The share of the budget the warning names is
`yeah-turn-output-warning-fraction' of the budget: the warning travels
once, before the budget is spent, and only a fraction between zero and
one warns."
  (let ((budget (yeah-turn-max-output turn)))
    (and (not (yeah-turn-output-warning-given turn))
         (> budget 0)
         (> (or yeah-turn-output-warning-fraction 0) 0)
         (< (or yeah-turn-output-warning-fraction 0) 1)
         (>= (yeah-turn-output-tokens turn)
             (* budget yeah-turn-output-warning-fraction))
         (< (yeah-turn-output-tokens turn) budget))))

(defun yeah-turn--maybe-budget-checkpoint (turn)
  "Write the budget checkpoint of TURN once, at the checkpoint share.
The checkpoint is the state file of the run: the last message it
delivered and the tail of its reasoning, written by the kernel before
the budget is spent.  The model can pass the path to `handoff' instead
of re-summarizing the work from memory -- the live session of
2026-12-30 handed off from memory seven times, and every handoff spent
a turn on the summary instead of the work.  The checkpoint rides once
per run, at `yeah-turn-budget-checkpoint-fraction' of the work budget;
a fraction of zero writes none.  Return the path of the checkpoint, or
nil when the run wrote none."
  (let ((budget (yeah-turn--work-budget turn))
        (fraction (or yeah-turn-budget-checkpoint-fraction 0)))
    (when (and (not (yeah-turn-budget-checkpoint-given turn))
               (> budget 0)
               (> fraction 0)
               (>= (yeah-turn-output-tokens turn)
                   (* budget fraction)))
      (setf (yeah-turn-budget-checkpoint-given turn) t)
      (let* ((output (yeah-turn-output-tokens turn))
             (path (make-temp-file
                    (format "yeah-budget-checkpoint-%s-"
                            (yeah-turn-id turn))
                    nil ".txt"))
             (tail (lambda (text limit)
                     (let ((text (or text "")))
                       (if (> (length text) limit)
                           (substring text (- (length text) limit))
                         text))))
             (text (format "Run: %s\nOutput: %d of %d work tokens\nCheckpoint share: %s\n\nLast message:\n%s\n\nReasoning tail:\n%s\n"
                           (yeah-turn-id turn)
                           output budget fraction
                           (funcall tail (yeah-turn--last-delivered-text turn)
                                    4096)
                           (funcall tail (yeah-turn-reasoning-seen turn)
                                    8192))))
        (with-temp-buffer
          (insert text)
          (write-region (point-min) (point-max) path nil 'no-message))
        (yeah-turn--write turn "budget-checkpoint"
                          (yeah-turn--context turn)
                          :path path :fraction fraction
                          :output output :budget budget)
        path))))

(defun yeah-turn--write-output-checkpoint (turn &optional at-spent)
  "Write the checkpoint file of the output budget of TURN.
The file holds the last message the run delivered and the tail of its
reasoning, and the journal names it.  AT-SPENT marks the write the
kernel makes at the spent budget itself (wave i338): the file is the
existing checkpoint refreshed with the last words of the run, and the
record carries `:at_spent', so a reader of the journal tells the
refresh from the first write.  Return the path of the file."
  (let* ((output (yeah-turn-output-tokens turn))
         (budget (yeah-turn-max-output turn))
         (percent (or yeah-turn-output-checkpoint-at 0))
         (path (or (and at-spent (yeah-turn-output-checkpoint-file turn))
                   (make-temp-file
                    (format "yeah-output-checkpoint-%s-"
                            (yeah-turn-id turn))
                    nil ".txt")))
         (tail (lambda (text limit)
                 (let ((text (or text "")))
                   (if (> (length text) limit)
                       (substring text (- (length text) limit))
                     text))))
         (text (format "Run: %s\nOutput: %d of %d output tokens\nCheckpoint percent: %d%s\n\nLast message:\n%s\n\nReasoning tail:\n%s\n"
                       (yeah-turn-id turn)
                       output budget percent
                       (if at-spent
                           "\nCheckpoint at the spent budget: yes"
                         "")
                       (funcall tail (yeah-turn--last-delivered-text turn)
                                4096)
                       (funcall tail (yeah-turn-reasoning-seen turn)
                                8192))))
    (with-temp-buffer
      (insert text)
      (write-region (point-min) (point-max) path nil 'no-message))
    (setf (yeah-turn-output-checkpoint-path turn) path
          (yeah-turn-output-checkpoint-file turn) path)
    (apply #'yeah-turn--write turn "budget-checkpoint"
           (yeah-turn--context turn)
           (append (list :path path :percent percent
                         :output output :budget budget)
                   (when at-spent (list :at_spent t))))
    path))

(defun yeah-turn--maybe-output-checkpoint (turn)
  "Write the handoff checkpoint of TURN at a percent of its output budget.
The checkpoint of the work budget (`yeah-turn--maybe-budget-checkpoint')
rides at a share of the work line; this one rides at a percent of the
whole budget, so the file exists even when the delivery reserve moves
the work line.  It rides at the settle that crossed the percent --
strictly before the refusal that the spent budget can hand the next
ask -- and it refuses nothing: a batch that still fits the budget
runs on.  The percent is `yeah-turn-output-checkpoint-at'; zero or a
hundred writes none.  Return the path of the checkpoint, or nil when
the run wrote none."
  (let ((budget (yeah-turn-max-output turn))
        (percent (or yeah-turn-output-checkpoint-at 0)))
    (when (and (not (yeah-turn-output-checkpoint-given turn))
               (> budget 0)
               (> percent 0)
               (< percent 100)
               (>= (yeah-turn-output-tokens turn)
                   (/ (* budget percent) 100)))
      (setf (yeah-turn-output-checkpoint-given turn) t)
      (yeah-turn--write-output-checkpoint turn))))

(defun yeah-turn--output-warning-text (turn)
  "Return the warning of the output budget of TURN for the model.
The warning names the tokens the run settled and the budget they
answer to, so that the model sees the size of its own thinking and
wraps the work up while it still can."
  (format (concat "The budget of the output tokens of this run is nearly "
                  "spent: %d of %d tokens.  Wrap the work up: do not start "
                  "more work than you can finish, and write the answer as "
                  "the text of your message, then call `finish' with a "
                  "short report of the run.  If the task will not fit "
                  "the budget that is left, do not start another tool: "
                  "call `handoff' with an exact next step (`next_step', "
                  "1024 characters at most) and the compact state "
                  "(`state', 4096 at most) the next run continues from; "
                  "every field is a nonempty string and the limits are "
                  "summary 2048, next_step 1024, state 4096, "
                  "remaining_risk 512 characters -- to fit the state, "
                  "restructure it (dump the bulk to a file and pass the "
                  "path), do not trim word by word.  If the task is "
                  "done, call `finish'.")
          (yeah-turn-output-tokens turn)
          (yeah-turn-max-output turn)))

(defun yeah-turn--output-checkpoint-text (path)
  "Return the notice of the checkpoint at PATH for the model of a run.
The notice names the file and the road: the model can pass the path
as the state of a `handoff' instead of re-summarizing the run from
memory, and it can go on working while the budget still holds."
  (format (concat "The kernel wrote a checkpoint of the state of this "
                  "run at %s: the last message and the tail of the "
                  "reasoning are in the file.  Continue the work, or "
                  "call `handoff' with next_step only -- pass the path "
                  "as the state of the handoff.")
          path))

(defconst yeah-turn--report-exempt-tools
  '("finish" "handoff" "todo_add" "todo_update" "todo_list")
  "The tools a model may call when every task of its list is done.
The run that asks for the report must let the model answer: the tool that
ends the run and the tools of the list itself are the answer, and a model
that has more work to do names that work in the list.")

(defun yeah-turn--tasks-done-p (turn calls)
  "Return non-nil when every task of the run of TURN is done.
CALLS are the calls the model asks for now.  A batch that calls the tool
that ends the run or a tool of the list itself is the answer of the model
and not work that the list forbids.

The list of the tasks is the plan of the model, and a model that closed
every task of its plan and then calls another tool contradicts itself: the
live run of 2026-12-01 closed the task that held its report and went on
with the work for twenty minutes, and the run asked it for the report only
when the budget of the calls ran out."
  (let* ((session (yeah-turn-session turn))
         (items (and session
                     (yeah-todo-items-of-run session (yeah-turn-id turn)))))
    (and items
         (cl-every (lambda (item)
                     (equal "done" (plist-get item :status)))
                   items)
         (not (cl-find-if (lambda (call)
                            (member (yeah-turn--tool-name (nth 0 call))
                                    yeah-turn--report-exempt-tools))
                          calls)))))

(defun yeah-turn--tasks-text (turn)
  "Return the question that asks the model of TURN to report or to name more.
The question names the tasks that are done, so that the model sees what its
list holds and does not have to read the list again to answer."
  (let* ((session (yeah-turn-session turn))
         (items (and session
                     (yeah-todo-items-of-run session (yeah-turn-id turn)))))
    (format (concat "Every task of your list is done (%s).  Do not call more "
                    "tools without naming the work that is left: write the "
                    "answer as the text of your message, then call `finish' "
                    "now with a short report of what remains undone, or add "
                    "a task for the work that is left and do it.")
            (if items
                (mapconcat #'yeah-todo--describe items "; ")
              "none"))))

(defun yeah-turn--report-text (turn)
  "Return the question that asks the model of TURN for its report."
  (format (concat "The budget of the calls of this run is spent: %d calls.  "
                  "Do not call more tools.  Write the answer as the text of "
                  "your message, then call `finish' now with a short report "
                  "of what you have changed and what remains undone.")
          (yeah-turn-max-calls turn)))

(defun yeah-turn--output-report-text (turn)
  "Return the question that asks the model of TURN for its report.
The question names the tokens the run spent, so that the model sees the
size of its own thinking and not only the refusal of the call.  It also
names the budget, because a model that burned its output on thinking must
see that no further work is affordable (wave i118).  The demand names
both of the exits of the micro-run architecture: an unfinished task is
handed to the next run by `handoff', a finished one ends in `finish' --
a demand that knows only `finish' leaves a model with work left no way
out but the blind call (the live run of 2026-12-15).

When the person already holds a substantive delivered answer, the demand
does not ask for it again: the live run of 2026-12-29 read \"write the
answer as the text of your message\" over an answer it had already
delivered, and wrote the same answer a second and a third time (wave
i297).  The delivered answer needs only the exit call."
  (format (concat "The budget of the output tokens of this run is spent: "
                  "%d of %d tokens.  Do not call more tools.  "
                  (if (yeah-turn--delivered-text-p turn)
                      (concat "The answer is already delivered: do not "
                              "write the answer again.  Call `finish' now "
                              "with a one-line summary of the run, or "
                              "`handoff' if the work is not done.")
                    (concat "If the task is not done, call `handoff' now -- "
                            "hand over the work with a compact `state' and "
                            "one exact `next_step' the next run continues "
                            "from: the `next_step' carries at most 1024 "
                            "characters and names no file that does not "
                            "exist -- a file you meant to write but did "
                            "not, describe by its content in the `state'.  "
                            "If the task is done, write the answer as the "
                            "text of your message, then call `finish' now "
                            "with a short report of what you have changed "
                            "and what remains undone.")))
          (yeah-turn-output-tokens turn)
          (yeah-turn-max-output turn)))

(defun yeah-turn--end-on-report (turn reason)
  "End TURN when the run asked for the report and the model did not give one.
The run ends as a failed run: a run that is asked to report and does not
report does not finish, and a run that ends as if it had finished is a false
success.  The record names REASON as the demand and the calls that were
made, so that the reader of the journal sees the cause and not only the
verdict.  The exception is the bottom of the delivery ladder: a run
whose composed answer sits whole in its final thinking does not end in
silence -- the kernel delivers the composition, and the records say the
delivery came from thinking (wave i96).

The road above it belongs to the words the person already holds.  The
live run of 2026-12-29 (session-3-c0617c) delivered its answer on the
refusal road of a spent output budget and still ended `failed', because
the exit call never landed: the verdict confused \"no exit call\" with
\"no answer\", and the demand it answered was a demand to write the
answer a second time.  When the journal holds a substantive delivered
message, the run is completed with the harness's hand and the assisted
finish names the rescue (wave i297).  The assistance switch governs
this road too: with it off, the strict verdict stands."
  (cond
   ((and yeah-turn-finish-assisted (yeah-turn--delivered-text-p turn))
    ;; The person holds substantive words: complete assisted, not a
    ;; false failed (wave i297).
    (yeah-turn--finish-assisted
     turn
     (or (yeah-turn--last-delivered-text turn)
         "the run reported its result in words")))
   ((yeah-turn--thinking-bottom-p turn)
    (yeah-turn--deliver-thinking-bottom turn))
   (t
    (yeah-turn--write turn "unfinished"
                      (yeah-turn--context
                       turn nil (yeah-turn-turn-event-id turn))
                      :payload (format "%s: the run made %d calls of the tools and the model did not report"
                                       reason
                                       (yeah-turn-calls turn))
                      :reason reason)
    (yeah-turn--fail turn
                     (format "%s and the model did not report" reason)))))

(defun yeah-turn--refuse-calls (turn calls transport answerer reason text budget)
  "Refuse in TURN the batch that the model brought.
The model reads the refusal where it made the call.
TRANSPORT asks the model, ANSWERER answers the requests of permission,
and CALLS is the batch that the refusal covers.
REASON is the short name of the reason of the refusal, TEXT is what the
model reads as the result of its call, and BUDGET is the budget of the
calls of the run, or nil when the refusal is not about that budget.

A call that the run does not allow is refused, and the refusal is the
result of the call: the model asked for a tool, the tool did not run, and
the model reads why.  A run that swallows the call leaves the model with a
question and no answer to it, and the model asks the same question again:
the live run of 2026-12-01 asked for its report twice, the run swallowed
both calls, and the report was never written.

The demand is written into the journal as a record of its own, so that a
reader of the journal sees that the run asked and the model did not answer.
A model that asks again after the refusal spends the budget of the demands,
and the run ends as a failed run that names the reason."
  (if (>= (yeah-turn-wrap-ups turn) yeah-turn-default-max-wrap-ups)
      (yeah-turn--end-on-report turn reason)
    (cl-incf (yeah-turn-wrap-ups turn))
    (cl-incf (yeah-turn-nudges turn))
    (let ((fields (list :payload text
                         :calls (yeah-turn-calls turn)
                         :demand (yeah-turn-wrap-ups turn))))
      (when budget
        (plist-put fields :budget budget))
      (apply #'yeah-turn--write turn "nudge"
             (yeah-turn--context turn nil (yeah-turn-turn-event-id turn))
             fields))
    (yeah-turn--refuse-batch turn calls text transport answerer)))

(defun yeah-turn--play-continuation-p (call)
  "Return the continuation of CALL, or nil.
The continuation is the third part of a call the transport carries: a
function that plays the next item of a scripted run when the result of
the call reaches the model.  A call that carries no continuation cannot
bring the run a next decision -- it is the kind of call a provider hands
back beside its own next request -- and a refusal of it must not ask the
model again: the ask would dangle, and the run would sit in `deciding'
until its deadline.  The finish and the handoff of a real wire carry no
continuation either: their refusal always rides the nudge path, which
asks only when the batch is silent."
  (let ((continue (nth 2 call)))
    (and (functionp continue) continue)))

(defun yeah-turn--journal-refused-calls (turn calls refusal id-base)
  "Journal every call of CALLS as refused with REFUSAL in TURN.
The request of the call and the refusal of it are written at the place
of the call, so that a reader of the log tells a refusal from a call
that never came; the keys of the calls are released, so the model may
ask for the same tool again.  ID-BASE names the calls of the journal.
Return the vector of the refusal results, in the order of the batch."
  (let ((results (make-vector (length calls) nil))
        (index 0))
    (dolist (call calls)
      (let* ((name (yeah-turn--tool-name (nth 0 call)))
             (args (nth 1 call))
             (kind (yeah-tools-kind name))
             (named-args (yeah-tools-named-args name args))
             (tool-call-id (format "%s-%s-%d" (yeah-turn-id turn)
                                    id-base index))
             (request-event-id
              (yeah-turn--write turn "tool-request"
                                (yeah-turn--context
                                 turn tool-call-id (yeah-turn-turn-event-id turn))
                                :tool name :args (format "%S" (yeah-mask-value args))
                                :kind kind
                                :named_args (yeah-mask-value named-args))))
        (aset results index (yeah-result-error refusal))
        (yeah-turn--write turn "tool-end"
                          (yeah-turn--context turn tool-call-id request-event-id)
                          :tool name :ok :false :payload refusal
                          :error t :exit_code 1)
        (setq index (1+ index))))
    ;; The calls of the batch settled: they are refused, and the keys of
    ;; them are free again, so that the model may ask for the same tool.
    (yeah-turn--release-calls turn calls)
    results))

(defun yeah-turn--refuse-batch (turn calls text transport answerer)
  "Write into the journal of TURN the refusal of the batch.
The model reads TEXT as the result of every call of the batch, and CALLS
is the batch the refusal covers.

The refusal is written at the place of the call: the request of the call
and the refusal of it, so that a reader of the log tells a refusal from a
call that never came.  The refusal is not a call of a tool, and the budget
of the calls does not count it: the budget bounds the work of the run, and
the refusal is the answer that ends the work.

The result of the call is delivered to the model the way the result of a
call that ran is delivered, so that the model reads the refusal where it
asked for the work.  A batch whose calls gave no way to answer them is
asked again with the demand, which is what the model reads then -- but
only when the run can go on from the answer: a batch with a continuation
dies with the ask, and the refusal rides the nudge path, which asks only
when the whole batch is silent."
  (let* ((refusal (format "The call was refused: %s" text))
         (results (yeah-turn--journal-refused-calls
                   turn calls refusal
                   (format "refusal-%d" (yeah-turn-wrap-ups turn)))))
    ;; The machine of the run says what happened: the call of the model was
    ;; answered, and the answer was a refusal.
    (yeah-turn--tick turn 'tool-call)
    (yeah-turn--tick turn 'tool-end)
    (yeah-turn--tick turn 'budget-ok)
    (setf (yeah-turn-pending-results turn)
          (append (yeah-turn-pending-results turn)
                  (list (cons calls results))))
    (yeah-turn--continue-batch turn)
    (unless (cl-some #'yeah-turn--play-continuation-p calls)
      ;; The provider gave no way to answer the call where it was made:
      ;; the run asks the model again, and the demand is what it reads.
      ;; A call that carries a continuation cannot be answered here: its
      ;; next decision dies with the ask -- the continuation that would
      ;; play it has nowhere to return to -- and the run would sit in
      ;; `deciding' until its deadline.  The live probe of 2026-12-18
      ;; (session-14-5c0cbe) held exactly that corpse: the refusal was
      ;; written, the run was asked, and the ask was never answered.
      (yeah-turn--ask turn text transport answerer))))

(defun yeah-turn--facts (turn)
  "Return the facts of TURN: what the run has cost so far.
The facts are the answer to the question a model of the run may ask: how
many calls it has made, how many requests it has sent, what the provider
has reported for them, and how much of the budget of the calls is left."
  (list :calls (yeah-turn-calls turn)
        :requests (yeah-turn--settled-requests turn)
        :nudges (yeah-turn-nudges turn)
        :wrap-ups (yeah-turn-wrap-ups turn)
        :budget (yeah-turn-max-calls turn)
        :input-tokens (yeah-turn--reported-tokens turn :input)
        :output-tokens (yeah-turn--reported-tokens turn :output)
        :compactions (yeah-turn-compactions turn)
        :elapsed (if (yeah-turn-started-at turn)
                      (- (float-time) (yeah-turn-started-at turn))
                    0)
        :question (yeah-turn-original-prompt turn)))

(defun yeah-turn--settled-requests (turn)
  "Return how many requests of TURN the provider settled.
The journal is the source: every settled request wrote one `usage'
record, and the count of the records of this run is the count of the
requests.  The asks of the run count the retries, the nudges and the
continuations too, and a number that counts them is a number the
journal contradicts -- a run whose tool says one number while its
journal says another teaches the model that its own numbers lie."
  (let ((run-id (yeah-turn-id turn))
        (count 0))
    (dolist (record (yeah-session-records (yeah-turn-session turn)))
      (when (and (equal (plist-get record :type) "usage")
                 (equal (plist-get record :run_id) run-id))
        (setq count (1+ count))))
    count))

(defun yeah-turn--reported-tokens (turn kind)
  "Return the tokens of KIND (:input or :output) TURN's journal reports.
The sum travels over the `usage' records of the run, the same records
the answer of the session reads: one number, one source."
  (let ((run-id (yeah-turn-id turn))
        (sum 0))
    (dolist (record (yeah-session-records (yeah-turn-session turn)))
      (when (and (equal (plist-get record :type) "usage")
                 (equal (plist-get record :run_id) run-id))
          (setq sum (+ sum (or (plist-get record kind) 0)))))
    sum))

;;;; The ceiling of the session

(defun yeah-turn--session-reported-tokens (turn)
  "Return the input and output tokens the session of TURN has spent.
The journal is the source: every settled request of every run of the
session wrote one `usage' record, and the sum of the session counts
all of them -- the runs before this one paid into the same session."
  (let ((sum 0))
    (dolist (record (yeah-session-records (yeah-turn-session turn)))
      (when (equal (plist-get record :type) "usage")
        (setq sum (+ sum
                     (or (plist-get record :input) 0)
                     (or (plist-get record :output) 0)))))
    sum))

(defun yeah-turn--session-ceiling (turn)
  "Return the ceiling of the tokens the session of TURN may spend.
The run captured the default of the kernel when it started; a ceiling
of zero bounds nothing."
  (yeah-turn-max-session-tokens turn))

(defun yeah-turn--session-ceiling-spent-p (turn calls)
  "Return non-nil when the session of TURN spent its ceiling of tokens.
The sum travels over every `usage' record of the session -- the runs
before this one paid too.  The exception is a batch whose CALLS carry
`finish' or `handoff': the run is ending, and the ceiling does not
stand in the way of the end."
  (let ((ceiling (yeah-turn--session-ceiling turn)))
    (and (> ceiling 0)
         (>= (yeah-turn--session-reported-tokens turn) ceiling)
         (not (yeah-turn--batch-carries-exit-p calls)))))

(defun yeah-turn--session-ceiling-text (turn)
  "Return the demand the model sees when TURN meets the session ceiling.
The demand names the tokens the session paid -- the input and the
output of every settled request of every run together -- and the
ceiling itself."
  (format "The ceiling of the session tokens is spent: this session has paid %d tokens (input and output of every settled request of every run together) of its ceiling %d.  Work tools are refused; write the answer as your message text and call `finish' now with what you have established."
          (yeah-turn--session-reported-tokens turn)
          (yeah-turn--session-ceiling turn)))

;;;; Dispatch and delivery

(defconst yeah-turn-delivery-refusal
  "The person has received no answer text: this run holds no message of
yours, and your finish summary is a report about the answer, not the
answer.  A note you sent with `say` is a note about the work -- the
person saw it on the road, and it is not the answer.  If your summary
already holds the answer, send that same text as your message.  Write
the answer now as the text of your message -- not in your thinking --
and call `finish' again.  The summary is not the road: the guard counts only the
words of your message.  The thinking is the road to the answer; the
person reads the message."
  "The truth a finish without words is answered with.
The live session of 2026-12-11 (session-2-e8ed40) ended three runs whose
summaries claimed this delivery while the journal held no
assistant-message record; the refusal tells the model what the journal
already knows, before the run can end on a claim the machine cannot
check.")

(defun yeah-turn-delivery-synthesis-refusal ()
  "Return the synthesis demand a second finish without words is answered with.
The separation of the reasoning from the message is the shape the
protocol promises (the way the Responses API of Codex carries typed
items); a provider whose shape breaks the contract is answered with the
demand that restores it -- the answer travels the message channel or
the person reads the raw road.  The live session of 2026-12-11
\(session-4-938e07) needed this second ask: the model was refused once
and finished again without words.  The language the demand names is
the setting of the person, the one clause of the prompt that follows
`yeah-language'."
  (format "The person has still received no words: your finish arrived without
message text, and the summary does not answer for it.  The composition
is already in your last thinking -- write it NOW, as the plain text of
your message, in %s.  Do not call
`finish' and do not call any tool: the next thing this run needs from
you is the answer itself.  If you finish again without writing the
text, the kernel delivers your raw thinking to the person, planning
words included."
          (yeah-i18n-language-name)))

(defun yeah-turn-delivery-refusal-with-thinking ()
  "Return the first refusal when the thinking already holds answer-like volume.
The live session of 2026-12-19 (session-2-4c26fe, turn 1) paid three
finish attempts, two nudges and 8439 output tokens to learn what the
kernel knew at the first refusal: the raw thought carried the
composition (`raw-thought' with :answer-in-thinking, wave i147).  The
hint rides the first refusal only when the volume is really there --
never as a promise of a composition nobody wrote.  The language the
refusal names is the setting of the person."
  (format "The person has received no answer text: this run holds no message of
yours, and your finish summary is a report about the answer, not the
answer.  The composition is already written -- it is in the thinking
this run accumulated.  Do not reason it out again: turn it into the
plain text of your message, in %s,
and call `finish' again.  The summary is not the road: the guard counts
only the words of your message.  The thinking is the road to the
answer; the person reads the message."
          (yeah-i18n-language-name)))

(defconst yeah-turn-bash-repeat-refusal
  "You already asked this exact command, and its answer is in your
context: read it again instead of asking the provider.  Nothing this run
did since that answer changed the world, so the same question has the
same answer.  If the world may have moved, vary the question or say what
changed."
  "The truth a repeated reading command is answered with.
The repeat guard fires only when the command reads, the repeat is
exact, and no mutating call of the run happened between the answer and
the question; a repeat that follows a change is a new question and
passes.")

(defconst yeah-turn-handoff-demand
  "You heard the warning of the output budget and asked for another
tool.  Do not start new work: the budget cannot hold it.  Call
`handoff' with an exact next step (`next_step', 1024 characters at
most) and the compact state (`state', 4096 at most) the next run
continues from, plus what was done (`summary', 2048 at most) and what
may go wrong (`remaining_risk', 512 at most) -- every field is a
nonempty string, and to fit the state, restructure it (dump the bulk
to a file and pass the path), do not trim word by word.  The handoff
is a transition, not a failure.  If the task is done instead, call
`finish' with a short report."
  "The demand after a run warned of its output budget and was ignored.
The model asked for a tool that does not end the run (wave i119).
After the warning the only acceptable calls are the ones that end the
run: `handoff' passes the task to the next micro-run, `finish' ends it.
Control: zero `yeah-turn-output-warning-fraction' (no warning is ever
given) or remove the guard branch, and the warning test of the unit
suite reds.")

(defun yeah-turn--finish-alone-p (calls)
  "Return non-nil when the batch is exactly one call of `finish'.
CALLS are the calls the model asks for now."
  (and (= 1 (length calls))
       (equal "finish" (yeah-turn--tool-name (nth 0 (car calls))))))

(defun yeah-turn--batch-carries-finish-p (calls)
  "Return non-nil when the batch carries a call of the finish tool.
CALLS are the calls the model asked for.  A batch that carries
`finish' is a batch the run is ending with, whether the model sent
the call alone or beside the tools that tidy
up its list: the delivery guard judges every such batch, because the
person is owed the words of the answer on every road that ends the
run.  The live session of 2026-12-13 (session-2-885f36) sent
`todo_update' beside `finish' and the batch slid past the guard that
knew only the lone finish -- the answer stayed in the summary."
  (cl-find-if (lambda (call)
                (equal "finish" (yeah-turn--tool-name (nth 0 call))))
              calls))

(defun yeah-turn--batch-carries-handoff-p (calls)
  "Return non-nil when the batch carries a call of the handoff tool.
CALLS are the calls the model asked for.  The call ends the run by
passing the task on, whichever position of the batch it takes: a model
that tidies its list beside the handoff still hands the task off."
  (cl-find-if (lambda (call)
                (equal "handoff" (yeah-turn--tool-name (nth 0 call))))
              calls))

(defun yeah-turn--batch-carries-exit-p (calls)
  "Return non-nil when the batch carries the call that ends the run.
CALLS are the calls the model asked for; the exit is `finish' or
`handoff'.  The budgets of the calls and of the output do not stand in
the way of an end, and after the output warning the only acceptable
work is the work that ends the run."
  (or (yeah-turn--batch-carries-finish-p calls)
      (yeah-turn--batch-carries-handoff-p calls)))

(defun yeah-turn--delivered-words-of-run (records run-id)
  "Return the payloads of the assistant-message words of RUN-ID in RECORDS.
RECORDS are the records of the session in append order.  The list
holds the payload of every `assistant-message' whose :run_id equals
RUN-ID and that carries no :progress, in append order -- the oldest
first, the newest last.  The question «what did the person receive
from this run» is answered here, once (wave i319): a reader that
measures the words against its own threshold measures the road this
run delivered, and a reader that wants the words themselves holds
them."
  (let ((words nil))
    (dolist (record records)
      (when (and (equal "assistant-message" (plist-get record :type))
                 (equal run-id (plist-get record :run_id))
                 ;; A note about the progress of the work (wave i86) is
                 ;; part of the transcript and is never the answer of
                 ;; the work.
                 (not (plist-get record :progress))
                 (stringp (plist-get record :payload)))
        (setq words (cons (plist-get record :payload) words))))
    (nreverse words)))

(defun yeah-turn--delivered-text-p (turn)
  "Return non-nil when TURN has delivered substantive text to the person.
The delivery is a fact of the journal: the words of this run
\(`yeah-turn--delivered-words-of-run') hold a payload of at least
`yeah-turn-delivery-min-text-chars' characters.  A model that wrote its
answer as message text reached the person; a run that handed back a
stray first token did not -- the live session of 2026-12-11
\(session-2-b6f2e4\) delivered the single character `T' over a full
answer that lived in its thinking, and the guard of wave i75 counted
the letter as words."
  (cl-some
   (lambda (payload)
     (>= (length payload) yeah-turn-delivery-min-text-chars))
   (yeah-turn--delivered-words-of-run
    (yeah-session-records (yeah-turn-session turn))
    (yeah-turn-id turn))))

(defun yeah-turn--last-delivered-text (turn)
  "Return the last text TURN delivered to the person, or nil.
The last payload of the words of this run
\(`yeah-turn--delivered-words-of-run') is the newest word the person
read -- the verdict road of wave i297 needs the words themselves, not
only the fact that some substantive message was delivered."
  (car (last (yeah-turn--delivered-words-of-run
              (yeah-session-records (yeah-turn-session turn))
              (yeah-turn-id turn)))))

(defun yeah-turn--longest-delivered-length (turn)
  "Return the length of the longest payload the run of TURN delivered.
The measure runs over every payload of the words of this run
\(`yeah-turn--delivered-words-of-run'), of any length, and answers 0
when the run delivered nothing -- a remark of three characters beside
a summary of a hundred does not hide the summary behind the threshold
of the substance (wave i319)."
  (let ((longest 0))
    (dolist (payload (yeah-turn--delivered-words-of-run
                      (yeah-session-records (yeah-turn-session turn))
                      (yeah-turn-id turn)))
      (setq longest (max longest (length payload))))
    longest))

(defun yeah-turn--terminal-delivered-word-p (records run-id)
  "Return non-nil when the words of RUN-ID in RECORDS end terminal.
RECORDS are the records of the session in append order.  A terminal
word is a substantive `assistant-message' of the run -- a payload of
the words of `yeah-turn--delivered-words-of-run' that holds at least
`yeah-turn-delivery-min-text-chars' characters -- that stands after
the last executed tool-end of the run: a `tool-end' with ok true
whose tool is neither `finish' nor `handoff', the two ends that close
a run and cannot stand between the words and the answer (the count
that reads them in is the counting artifact the study of wave i324
warns of).  A run that executed no tool holds the word it wrote at
the end of its road by default: the word the person read before the
finish is the final text of the run, and a copy of the answer beside
it would read twice.  The question «does the answer the finish
carries still have a channel to the person» is answered here, once:
words the run wrote mid-road -- a plan sentence the road outgrew --
do not stand between the answer and the person, and the finish beside
them delivers the answer instead of dropping it (wave i353)."
  (let ((terminal nil))
    (dolist (record records)
      (cond
       ((and (equal "tool-end" (plist-get record :type))
             (equal run-id (plist-get record :run_id))
             (eq (plist-get record :ok) t)
             (not (member (plist-get record :tool) '("finish" "handoff"))))
        ;; The road moved on: a word that stood at the end of it stands
        ;; no longer -- the next word, if any, must stand after this
        ;; end to be the word the person reads at the finish.
        (setq terminal nil))
       ((and (equal "assistant-message" (plist-get record :type))
             (equal run-id (plist-get record :run_id))
             (not (plist-get record :progress))
             (stringp (plist-get record :payload))
             (>= (length (plist-get record :payload))
                 yeah-turn-delivery-min-text-chars))
        (setq terminal t))))
    terminal))

(defun yeah-turn--answer-in-thinking-p (turn)
  "Return non-nil when the raw thought of TURN carries answer-like volume.
The message channel of the run stayed empty -- no `assistant-message'
record of this run holds substantive words -- while the reasoning the
run accumulated holds at least `yeah-turn-delivery-thinking-min-chars'
characters.  A road of this volume carries a composition: the kernel
names the fact in the journal while the run is still alive, and the
death of the run stops being the first place the fact shows (wave i147)."
  (and (not (yeah-turn--delivered-text-p turn))
       (>= (length (yeah-turn-reasoning-seen turn))
           (max 1 yeah-turn-delivery-thinking-min-chars))))

(defun yeah-turn--repeat-count (turn text)
  "Return how many asks of TURN carried the short TEXT.
The count is the fact of the journal of the run: an alist entry the
answer road wrote for every ask that answered below the substance
threshold.  A text nobody recorded repeats zero times."
  (or (alist-get text (yeah-turn-short-message-seen turn) nil nil 'equal)
      0))

(defun yeah-turn--repeated-short-answer-p (turn)
  "Return non-nil when a short answer of TURN repeated to an answer.
A short text the model sent once is a stray token; the same text on
two asks and more is the deliberate answer of the model -- the
delivery guards trust it like the words of a substantive message."
  (cl-some
   (lambda (count) (>= count 2))
   (mapcar #'cdr (yeah-turn-short-message-seen turn))))

(defun yeah-turn--repeated-short-answer (turn)
  "Return the short answer of TURN that repeated to an answer, or nil.
The returned text is the trimmed text the count was taken on: the
kernel journals it as the payload of the message it delivers."
  (cl-find-if (lambda (entry) (>= (cdr entry) 2))
              (yeah-turn-short-message-seen turn)))

(defun yeah-turn--promote-repeated-short-answer (turn)
  "Journal the repeated short answer of TURN as the message of the run.
A short word the model sent on two asks and more is its answer: the
kernel writes it as an `assistant-message' marked `:short', so the
reader of the journal sees a delivery, not a silence -- and the
delivery guards above this point treat the run as one that spoke.
The promotion rides once per run."
  (when (and (not (yeah-turn-short-message-delivered turn))
             (yeah-turn--repeated-short-answer-p turn))
    (setf (yeah-turn-short-message-delivered turn) t)
    (yeah-turn--write turn "assistant-message"
                      (yeah-turn--context
                       turn nil (yeah-turn-turn-event-id turn))
                      :payload (car (yeah-turn--repeated-short-answer turn))
                      :short t)))

(defun yeah-turn--final-thinking (turn &optional skip-tool-call-id)
  "Return the final block of the thinking of TURN, bounded from its end.
The block is the reasoning the run wrote after the last tool result of
its own: the words the model composed on the way to the answer it
believed it was writing as its message.  A tool result resets the block,
because the road before the last result is the road to that result, not
to the answer.  SKIP-TOOL-CALL-ID names a tool result that does not
reset the block: the `finish' call of this very settlement -- its result
is the end of the road, not a tool on it.  The block is cut at
`yeah-turn-delivery-thinking-max-chars' characters from its end, because
the end is where the composition of the answer lives."
  (let ((blocks nil))
    (dolist (record (yeah-session-records (yeah-turn-session turn)))
      (when (equal (yeah-turn-id turn) (plist-get record :run_id))
        (cond
         ((equal "tool-end" (plist-get record :type))
          (unless (or (and skip-tool-call-id
                           (equal skip-tool-call-id
                                  (plist-get record :tool_call_id)))
                      ;; A refusal changes no world and no composition:
                      ;; the road continues through it, and a reset here
                      ;; would cut the continuous reasoning of the
                      ;; provider inside a sentence -- the live session
                      ;; of 2026-12-11 joined mid-word between the
                      ;; requests («…журнал, бу | фер…», wave i99).
                      (string-match-p "-refusal-"
                                      (or (plist-get record :tool_call_id) "")))
             (setq blocks nil)))
         ((equal "reasoning" (plist-get record :type))
          (push (plist-get record :payload) blocks)))))
    (let* ((text (apply #'concat (nreverse blocks)))
           (bound (max 1 yeah-turn-delivery-thinking-max-chars)))
      (if (> (length text) bound)
          (substring text (- (length text) bound))
        text))))

(defun yeah-turn--cyrillic-share (text)
  "Return the share of Cyrillic letters among the letters of TEXT.
ASCII letters count against the share: a paragraph of English
meta-planning scores near zero, a paragraph of the answer scores near
one."
  (let ((cyrillic 0) (letters 0) (i 0))
    (while (< i (length text))
      (let ((ch (aref text i)))
        (cond
         ((and (>= ch #x410) (<= ch #x44F)) (cl-incf cyrillic)
          (cl-incf letters))
         ((and (>= ch #x401) (<= ch #x451)) (cl-incf cyrillic)
          (cl-incf letters))
         ((and (>= ch ?a) (<= ch ?z)) (cl-incf letters))
         ((and (>= ch ?A) (<= ch ?Z)) (cl-incf letters))))
      (cl-incf i))
    (if (zerop letters) 0.0 (/ (float cyrillic) letters))))

(defun yeah-turn--block-opens-mid-sentence-p (turn &optional skip-tool-call-id)
  "Return non-nil when the final block of TURN opens mid-sentence.
The reasoning of a provider whose road is continuous across the rounds
joins mid-sentence or mid-word between the requests: the reset of the
block lands inside a sentence, and a delivered answer would open on a
fragment -- the live session of 2026-12-11 (session-3-ba4315) joined
«…где Yeah | пишется…» between its requests.  The road before the
block holds the answer: the character that precedes the block in the
road is a sentence or paragraph boundary only when the block opens
clean.  A block that opens at the head of the road opens clean.
Optional SKIP-TOOL-CALL-ID names a tool result that does not reset the
block, as in `yeah-turn--final-thinking'."
  (let ((road nil)
        (reset-point 0))
    (dolist (record (yeah-session-records (yeah-turn-session turn)))
      (when (equal (yeah-turn-id turn) (plist-get record :run_id))
        (cond
         ((equal "tool-end" (plist-get record :type))
          (unless (or (and skip-tool-call-id
                           (equal skip-tool-call-id
                                  (plist-get record :tool_call_id)))
                      (string-match-p "-refusal-"
                                      (or (plist-get record :tool_call_id) "")))
            (setq reset-point (length road))))
         ((equal "reasoning" (plist-get record :type))
          (setq road (concat road (plist-get record :payload)))))))
    (and (> reset-point 0)
         (> (length road) reset-point)
         (not (string-match-p "[.!?…][ \t\n]*\\'"
                              (substring road 0 reset-point))))))

(defun yeah-turn--strip-latin-head (text)
  "Return TEXT without the Latin planning sentences at its head.
The planning may fuse with the answer inside one paragraph: the live
session of 2026-12-13 (session-4-f960f0) delivered \"Then finish with
a short summary in Russian (the run report).Автопортрет...\" -- the
English sentence and the Cyrillic answer in one block, no blank line
between them, so the walk of the paragraphs held the planning and the
answer together.  Leading sentences whose letters are mostly Latin
are cut while a Cyrillic-dominant suffix of at least
`yeah-turn-delivery-min-text-chars' characters remains; a text whose
head is not Latin planning keeps its shape, and the delivery never
loses words it cannot classify."
  (let ((cut 0)
        (tries 0)
        (result text)
        (keep-going t))
    (while (and keep-going (< tries 6))
      (setq tries (1+ tries))
      (if (not (string-match "\\`[^.!?…\n]*[.!?…][ \t\n]*" result))
          (setq keep-going nil)
        (let* ((sentence (substring result 0 (match-end 0)))
               (rest (substring result (match-end 0)))
               (share (yeah-turn--cyrillic-share sentence)))
          (if (and (< share 0.3)
                   (>= (length rest)
                       (max 1 yeah-turn-delivery-min-text-chars))
                   (>= (yeah-turn--cyrillic-share rest) 0.3))
              (setq cut (+ cut (match-end 0))
                    result rest)
            (setq keep-going nil)))))
    (if (> cut 0)
        (substring text cut)
      text)))

(defun yeah-turn--repair-answer-seams (text)
  "Return TEXT with the seams of a composed answer opened.
The live session of 2026-12-17 (session-2-514de3) delivered a thinking
whose sentences glued where the script switched or a sentence opened:
`sentences.Запрос', `изменялось.The', `клеймов.The task'.  The stream
of the provider carried no whitespace at those seams, the answer read
as fragments instead of one text, and both cleaners of the delivery --
the sentence walk of the head and the paragraph walk of the
composition -- could not part the planning from the answer through the
glue.  A seam opens with one space: between a Cyrillic and a Latin
letter, and after a sentence end before an uppercase letter or a letter
of the other script.  A dot between lowercase letters of one script
keeps its place (`spec.json'), and the continuous road of the provider
that joins mid-word keeps its word: the letters of one script do not
part."
  ;; `case-fold-search' is bound off: the classes name their cases
  ;; exactly, and `spec.json' keeps its dot while `sentences.Запрос'
  ;; opens.  Without the binding the class [A-Z] matches a lowercase
  ;; letter through the fold, and every dotted name of the project
  ;; falls apart.
  (let ((case-fold-search nil))
    (replace-regexp-in-string
     "\\([.!?…]\\)\\([А-ЯЁA-Z]\\)" "\\1 \\2"
     (replace-regexp-in-string
      "\\([A-Za-z][.!?…]\\)\\([А-Яа-яЁё]\\)" "\\1 \\2"
      (replace-regexp-in-string
       "\\([А-Яа-яЁё][.!?…]\\)\\([A-Za-z]\\)" "\\1 \\2"
       (replace-regexp-in-string
        "\\([А-Яа-яЁё]\\)\\([A-Za-z]\\)" "\\1 \\2"
        (replace-regexp-in-string
         "\\([A-Za-z]\\)\\([А-Яа-яЁё]\\)" "\\1 \\2"
         text)))))))


(defun yeah-turn--strip-latin-tail (text)
  "Return TEXT without the Latin planning sentences at its tail.
The mirror of `yeah-turn--strip-latin-head': the live session of
2026-12-17 (session-2-514de3) ended its composition with the English
planning that rode in the same paragraph, glued at the seams, and the
paragraph walk could not part them.  Trailing sentences whose letters
are mostly Latin are cut while a Cyrillic-leaning head of at least
`yeah-turn-delivery-min-text-chars' characters remains; a text whose
tail is not Latin planning keeps its shape."
  (let ((cut 0)
        (tries 0)
        (result text)
        (keep-going t))
    (while (and keep-going (< tries 6))
      (setq tries (1+ tries))
      (if (not (string-match "[^.!?…\n]*[.!?…][ \t\n]*\\'" result))
          (setq keep-going nil)
        (let* ((end (match-beginning 0))
               (sentence (substring result end))
               (head (substring result 0 end))
               (share (yeah-turn--cyrillic-share sentence)))
          (if (and (< share 0.3)
                   (>= (length head)
                       (max 1 yeah-turn-delivery-min-text-chars))
                   (>= (yeah-turn--cyrillic-share head) 0.3))
              (setq cut end
                    result head)
            (setq keep-going nil)))))
    (if (> cut 0)
        (substring text 0 cut)
      text)))

(defun yeah-turn--select-cyrillic-composition (text)
  "Return the strongest Cyrillic composition inside TEXT.
Split TEXT into paragraphs and hold the longest contiguous run whose
letters lean Cyrillic; a paragraph of the composition may carry many
Latin identifiers.  The live tail of session-2-b027d5 (2026-12-14)
held a Russian composition between two planning roads: English
meta-planning before it and more English planning after it.  The old
suffix walk stopped at that later planning and kept the raw 16 KiB
block whole.  A longest run drops both roads.

When the paragraph immediately before the run ends with a Markdown
heading -- the bold heading of this live composition, or a top-level
heading of an older one -- that heading travels with the answer.  The
run must hold at least the substance threshold; a text with no such
run keeps its raw shape, because the cleaner never loses words it
cannot classify."
  (let* ((paragraphs (split-string text "\n\n+" t))
         (best-start nil)
         (best-length 0)
         (start nil)
         (length 0))
    (cl-loop
     for paragraph in paragraphs
     for index from 0
     do (if (>= (yeah-turn--cyrillic-share paragraph) 0.25)
            (progn
              (unless start
                (setq start index))
              (setq length (1+ length)))
          (when (and start (> length best-length))
            (setq best-start start
                  best-length length))
          (setq start nil
                length 0)))
    (when (and start (> length best-length))
      (setq best-start start
            best-length length))
    (if (or (null best-start) (< best-length 1))
        text
      (let* ((end (+ best-start best-length))
             (body (apply #'concat
                          (nth best-start paragraphs)
                          (mapcar (lambda (paragraph)
                                    (concat "\n\n" paragraph))
                                  (seq-subseq paragraphs (1+ best-start)
                                              end))))
             (anchor "")
             (before (and (> best-start 0)
                          (nth (1- best-start) paragraphs))))
        (when (and before
                   (string-match
                    "\\(?:^# [^\n]+\\|\\*\\*[^*]+\\*\\*\\)[ \t\n]*\\'"
                    before))
          (setq anchor (substring before (match-beginning 0))))
        (if (and (string-match-p "[^ \t\n]" anchor)
                 (>= (+ (length anchor) (length body))
                     (max 1 yeah-turn-delivery-min-text-chars)))
            (concat anchor "\n\n" body)
          body)))))

(defun yeah-turn--composed-answer (turn &optional skip-tool-call-id)
  "Return the final thinking of TURN as the answer, cleaned for delivery.
Optional SKIP-TOOL-CALL-ID names the tool result that does not reset
the road, as in `yeah-turn--final-thinking'.
The raw tail of the thinking begins with the meta-planning of the
composition -- the live session of 2026-12-11 delivered the English
words `Keep paragraphs tight... Write it.' ahead of the Russian answer,
and the bound of `yeah-turn-delivery-thinking-max-chars' cuts the text
from its end, so the first word of the answer arrived with its head
sliced off.  The cleaner delivers from the last top-level markdown
heading: a composed answer titles itself.  Without a heading it
delivers from the paragraph boundary that opens the Cyrillic suffix of
the text -- the longest run of paragraphs whose letters are mostly
Cyrillic.  A text that has neither keeps its raw shape: the delivery
never loses words it cannot classify."
  (let* ((text (yeah-turn--final-thinking turn skip-tool-call-id))
         ;; The seams of the stream open first: the cleaners walk
         ;; sentences and paragraphs, and a glued seam holds the
         ;; planning and the answer in one piece neither can part.
         (text (yeah-turn--repair-answer-seams text))
         ;; A block that opens mid-sentence opens on a fragment of the
         ;; road the reset cut: the head is dropped at the first
         ;; sentence boundary inside the block, and the cut never takes
         ;; the answer below the substance threshold (wave i99).
         (text (if (and (yeah-turn--block-opens-mid-sentence-p
                         turn skip-tool-call-id)
                        (string-match
                         "\\`[^.!?…\n]*[.!?…][ \t\n]*" text)
                        (>= (- (length text) (match-end 0))
                            (max 1 yeah-turn-delivery-min-text-chars)))
                   (substring text (match-end 0))
                 text))
         ;; The cleaner delivers from the last top-level heading, the
         ;; way its docstring always said: a road that holds several
         ;; compositions -- the refusals no longer reset the block
         ;; (wave i99) -- keeps every earlier heading, and the answer
         ;; is titled by the composition that ends the road.
         (heading (if (string-match-p "\\`# " text)
                      0
                    (let ((pos 0) found)
                      (while (string-match "\n# " text pos)
                        (setq found (match-beginning 0)
                              pos (match-end 0)))
                      (when found
                        ;; the heading itself travels with the answer
                        (1+ found)))))
         (answer (if heading (substring text heading) text)))
  ;; A top-level heading may anchor an older composition, but it does
  ;; not protect the answer from later planning: the live session of
  ;; 2026-12-14 ended its raw block with "Let me make the call."  The
  ;; selector holds the strongest Cyrillic run, carries a bold or
  ;; heading anchor back into the answer, and drops planning on either
  ;; side.
  (yeah-turn--strip-latin-tail
   (yeah-turn--strip-latin-head
    (yeah-turn--select-cyrillic-composition answer)))))

(defun yeah-turn--thinking-bottom-p (turn)
  "Return non-nil when TURN can end with its thinking delivered.
The person has received no words of the run, and the final block of the
thinking holds at least `yeah-turn-delivery-thinking-min-chars'
characters: the composition the model wrote on the road to the answer it
believed it was writing as its message.  A run whose composition is this
substantial does not end in silence -- the kernel delivers it.  A run
that repeated a short answer across its asks has already spoken: the
person holds its word, and the thinking is not a substitute for it."
  (and (not (yeah-turn--delivered-text-p turn))
       (not (yeah-turn--repeated-short-answer-p turn))
       (>= (length (yeah-turn--final-thinking turn))
           (max 1 yeah-turn-delivery-thinking-min-chars))))

(defun yeah-turn--deliver-thinking-bottom (turn)
  "Deliver the final thinking of TURN as the answer, and end the run.
The run reached its last resort -- the budget of its wrap-ups or of its
nudges is spent, the person has received no words, and the final block
of the thinking holds a composed answer.  The kernel delivers that block
as the message, marked as coming from thinking, and the finish record
says the call was the harness's.  The live session of 2026-12-12
\(session-2-de7533, the run of 06:07 UTC) died exactly one step above
this bottom: the ceiling of the wrap-ups, spent by the budget demand,
swallowed the second `finish' of the model before the delivery could
fire, and the run ended unfinished with the whole answer in its
thinking.  The verdict is completed: the person holds the words, and
the records carry the truth of the channel."
  (yeah-turn--remember-provider-shape turn)
  (yeah-turn--write turn "assistant-message"
                    (yeah-turn--context
                     turn nil (yeah-turn-turn-event-id turn))
                    :payload (yeah-turn--composed-answer turn)
                    :from-thinking t)
  (yeah-turn--write turn "finish"
                    (yeah-turn--context
                     turn nil (yeah-turn-turn-event-id turn))
                    :summary "the answer was delivered from the model's thinking"
                    :from-thinking t :assisted t)
  (yeah-turn--tick turn 'no-tool-calls)
  (yeah-turn--mark-done turn))

(defun yeah-turn--provider-shape-known-p (turn)
  "Return non-nil when the model of TURN already proved its shape.
The proof is a delivery from thinking: a run whose content channel
stayed silent while its final block of thinking held the composition.
The proof belongs to the model that made it, not to the whole session:
a session may change its model during a fallback.  The memory lives on
the session object -- no global carries it -- and stays useful only for
the same model (wave i116; the live session of 2026-12-13 changed its
channel shape within one session)."
  (let ((memory (plist-get (yeah-turn-session turn)
                           :delivery-shape-thinking))
         (model (or (yeah-turn-request-model turn) "unknown")))
    (if (listp memory)
        (cdr (assoc model memory #'equal))
      ;; A boolean left by an older process is kept for the run that
      ;; made it; the next delivery rewrites it as a model-keyed one.
      memory)))

(defun yeah-turn--remember-provider-shape (turn)
  "Remember on the model of TURN that its prose lives in thinking.
The proof is a delivery from thinking this run made."
  (let* ((session (yeah-turn-session turn))
         (model (or (yeah-turn-request-model turn) "unknown"))
         (memory (plist-get session :delivery-shape-thinking))
         (entry (cons model t)))
    (plist-put
     session :delivery-shape-thinking
     (if (listp memory)
         (cons entry (cl-remove model memory :key #'car :test #'equal))
       (list entry)))))

(defun yeah-turn--user-reports-thinking-leak-p (prompt)
  "Return non-nil when PROMPT reports thinking leaked into the answer.
Such a report is stronger than the shape memory: the model may have
changed its channel after a correction, and the next run must earn the
shortcut again instead of repeating the defect."
  (and (stringp prompt)
       (let ((case-fold-search t))
         (string-match-p
          "thinking leaked\\|размышления попали\\|размышлений попала\\|часть размышлений"
          prompt))))

(defun yeah-turn--forget-provider-shape (turn)
  "Forget every thinking-shape proof held by the session of TURN.
A report that thinking leaked invalidates the old proof: the user has
seen the failure, and the next run must walk the delivery ladder again
instead of trusting a model-keyed shortcut."
  (plist-put (yeah-turn-session turn) :delivery-shape-thinking nil))

(defun yeah-turn--summary-of-batch (calls)
  "Return the summary string the batch hands to `finish', or nil.
CALLS is the batch: a call of `finish' carries its summary as the
first element of its arguments; a batch without `finish' answers nil.
The arguments arrive in any shape the wire sends and are normalized
here, idempotently (wave i317)."
  (let ((summary nil))
    (dolist (call (mapcar #'yeah-turn--normalize-call-args calls))
      (when (equal "finish" (yeah-turn--tool-name (nth 0 call)))
        (let ((args (nth 1 call)))
          (when (and (consp args) (stringp (car args)))
            (setq summary (car args))))))
    summary))

(defun yeah-turn--finish-answer-of-batch (calls)
  "Return the answer string the batch hands to `finish', or nil.
CALLS is the batch: a call of `finish' may carry its answer as the
second element of its arguments, beside the report of the summary.
The answer is the text the person reads; the summary is the report of
the run.  A batch without `finish', or a finish without an answer,
answers nil.  The arguments arrive in any shape the wire sends and are
normalized here, idempotently (wave i317)."
  (cl-loop
   for call in (mapcar #'yeah-turn--normalize-call-args calls)
   when (equal "finish" (yeah-turn--tool-name (nth 0 call)))
   thereis (let ((args (nth 1 call)))
             (and (consp args) (consp (cdr args))
                  (stringp (nth 1 args))
                  (not (string-empty-p (nth 1 args)))
                  (nth 1 args)))))

(defun yeah-turn--maybe-promote-summary (turn calls)
  "Deliver the substantial summary of a batch as the message of TURN.
CALLS is the batch.  A finish whose summary holds at least
`yeah-turn-delivery-summary-min-chars' characters is the answer the
model wrote where it stood: the kernel journals it as the message of
the run and lets the finish end the run on it.  Two arms serve the
one condition (wave i319): a run that delivered no message of
`yeah-turn-delivery-min-text-chars' characters keeps the rule of
wave i110; a run that already delivered words promotes the summary
when it is longer than the longest payload the run delivered -- the
remarks on the road are not the answer, and a summary the person
reads whole beside them is (the live session session-2-63b4a3 ended
its first turn on remarks of 82 and 109 characters that hid a summary
of 261).  The live session of 2026-12-13 (session-2-885f36) wrote a
summary of hundreds of characters beside its finish -- the person
read it in the client while the journal swore the person had received
no words; the promotion makes the journal tell the truth (wave i110)."
  (let ((summary (yeah-turn--summary-of-batch calls)))
    (when (and (yeah-turn--batch-carries-finish-p calls)
               (stringp summary)
               (or (and (not (yeah-turn--delivered-text-p turn))
                        (>= (length summary)
                            yeah-turn-delivery-summary-min-chars))
                   (and (> (yeah-turn--longest-delivered-length turn) 0)
                        (> (length summary)
                           (yeah-turn--longest-delivered-length turn)))))
      (setf (yeah-turn-summary-promoted turn) t)
      (apply #'yeah-turn--write turn "assistant-message"
             (yeah-turn--context
              turn nil (yeah-turn-turn-event-id turn))
             (list :payload summary :from-summary t)))))

(defun yeah-turn--normalize-call-args (call)
  "Return CALL with its arguments in the positional form the registry declares.
A call arrives as (TOOL ARGS CB), and ARGS reaches the kernel in any
of three shapes: the plist gptel delivers, the positional list the
registry expects, or a string that holds the list.  The conversion
runs once, at the entry of the batch (`yeah-turn--take-calls'), and a
reader that is handed a call from outside that road normalizes again
-- the conversion is idempotent, a positional list passes through
untouched (wave i317)."
  (let* ((name (yeah-turn--tool-name (nth 0 call)))
         (raw (nth 1 call))
         (args (if (stringp raw)
                   (condition-case nil
                       (car (read-from-string raw))
                     (error nil))
                 raw)))
    (list (nth 0 call)
          (yeah-tools-normalize-args name args)
          (nth 2 call))))

(defun yeah-turn--take-calls (turn answerer transport calls &optional info)
  "Take into TURN the batch that a response of the model brought, on TRANSPORT.
CALLS run at once when the turn can take them, and wait when another batch
is already in flight.  A batch that arrives while the turn is deciding
runs at once, and a batch that arrives while another one is running
waits: the calls that are not running yet are kept, and they run when the
running batch has settled.
ANSWERER answers the requests of permission the batch may raise.
The turn is not broken by such a decision: the machine has no transition
for a decision that arrives while the tools run, and the decision is not
lost either."
  ;; The fold of the road is settled before the batch is taken: the
  ;; reasoning the request streamed is the road to the calls it asks
  ;; for, and a tail the fold still holds (fewer characters than the
  ;; fold writes) belongs to the journal before anything reads it back.
  ;; The delivery guard and the last-resort synthesis of a lone
  ;; `finish' both measure the final block of the thinking in the
  ;; records of the journal; the live session of 2026-12-11
  ;; (session-3-ba4315) held a tail of 193 characters in the fold
  ;; through the whole settlement, and the answer the person received
  ;; stopped mid-word -- the missing closing paragraph travelled the
  ;; journal as a stray `reasoning' record written after the `finish'
  ;; itself.  The flush is a no-op when the fold is empty.
  (yeah-turn--flush-reasoning turn)
  (let ((streamed (and (listp info)
                       (plist-get info :yeah-streamed-text))))
    (when (and (stringp streamed) (not (string-empty-p streamed)))
      ;; The model wrote these words before it asked for the tools: the
      ;; journal keeps them, so a replay after a restart shows the
      ;; answer the live wire showed.  The record precedes the calls of
      ;; the batch: the chronology of the wire is the chronology of the
      ;; journal.  The live turn of 2026-12-08 14:19 wrote its whole
      ;; self-portrait beside the call of `finish', and the restart of
      ;; the agent in Paseo lost the answer and kept the verdict -- the
      ;; words were nowhere in the journal.  A stray token below the
      ;; substance threshold (wave i83) is journaled as `stray-text'
      ;; and travels no wire: the live session of 2026-12-11
      ;; (session-4-938e07) put the single letters `Ж' and `С' on the
      ;; content channel while the whole answer sat in reasoning, and
      ;; the ACP layer carried them to the person as message chunks.
      (apply #'yeah-turn--write turn
             (if (yeah-turn--substance-p streamed)
                 "assistant-message"
               "stray-text")
             (yeah-turn--context
              turn nil (yeah-turn-turn-event-id turn))
             :payload streamed
             (unless (yeah-turn--substance-p streamed)
               (list :road "streamed")))))
  ;; One entry for the arguments (wave i317): every argument the
  ;; transport brought is converted once, here, before any reader of
  ;; the batch runs -- the readers below read `(nth 1 call)' and see
  ;; the positional form the registry declares, whichever shape the
  ;; model sent.
  (setq calls (mapcar #'yeah-turn--normalize-call-args calls))
  (let ((new (yeah-turn--accept-calls turn calls)))
    (when (and new (eq (yeah-turn-state turn) 'deciding))
      ;; A short answer the model repeated across its asks is its
      ;; word: the promotion journals it as the message before any
      ;; guard of the delivery measures the run, so the finish beside
      ;; it is not refused.
      (yeah-turn--promote-repeated-short-answer turn)
      (yeah-turn--maybe-promote-summary turn new))
    (cond
     ((null new)
      nil)
     ((eq (yeah-turn-state turn) 'deciding)
      (yeah-turn--tick turn 'stream-end)
      (cond
       ((and (not yeah-destructive-allow)
             (yeah-destructive-batch-p
              new (plist-get (yeah-turn-session turn) :cwd)))
        ;; The person is not at the keyboard (profile auto) or answers
        ;; from habit (profile build): the destruction of the tree is
        ;; refused before any permission question, because the session
        ;; of 2026-12-18 15:33 UTC (session-17-9b66bc) removed the whole
        ;; working repository with 'rm -rf tests/checks/../..' and the
        ;; permission road passed it.  The refusal is structural: it
        ;; does not depend on the profile, and
        ;; 'yeah-destructive-allow' names the only person who may open
        ;; it.
        (yeah-turn--refuse-calls turn new transport answerer
                                 "a destructive command on the tree is refused structurally"
                                 yeah-destructive-refusal
                                 nil)
        nil)
       ((yeah-turn--response-cut-p turn)
        ;; A response the provider cut at the bound of one response is
        ;; not executed (L9, first half): the cut may have landed in
        ;; the middle of a call's arguments, and a call whose arguments
        ;; are half a line is exactly the call the readers must not
        ;; see.  The provider's own word names the cut when it is
        ;; visible (wave i354), and the usage numbers of wave i335
        ;; answer when it is not; the refusal rides `yeah-turn--refuse-calls' like every
        ;; demand of this chain, so a loop of cut responses is bounded
        ;; by the wrap-ups as much as by the tokens.  The delivered
        ;; message keeps its road: this guard refuses CALLS, never the
        ;; words the model wrote.
        (let ((bound (yeah-turn--response-cut-p turn)))
          (yeah-turn--refuse-calls
           turn new transport answerer
           "the response was cut by the output bound"
           (yeah-turn--response-cut-text
            (or (nth 1 (yeah-turn-last-usage turn)) 0)
            bound
            (yeah-turn-last-stop-reason turn))
           bound))
        nil)
       ((yeah-turn--calls-budget-spent-p turn new)
        ;; The budget of the calls of the run is spent: the run refuses the
        ;; call, and the model reads the refusal as the result of it.
        (yeah-turn--refuse-calls turn new transport answerer
                                 "the budget of the calls was spent"
                                (yeah-turn--report-text turn)
                                (yeah-turn-max-calls turn)))
       ((yeah-turn--calls-delivery-needed-p turn new)
        ;; The budget of the calls keeps its reserve for the delivery
        ;; (wave i155): work that runs behind the line never leaves the
        ;; person an answer, because the budget dies right behind it.
        ;; The demand rides the budget of the wrap-ups, and a compliant
        ;; model ends the run with the answer; a model that keeps
        ;; calling ends the run as a failed run that names the line.
        (yeah-turn--refuse-calls turn new transport answerer
                                 "the delivery line of the calls was reached"
                                 (yeah-turn--calls-delivery-text turn)
                                 (yeah-turn-max-calls turn)))
       ((yeah-turn--kernel-handoff-p turn new)
        ;; The budget of the output tokens of the run is spent, and the
        ;; kernel owns the handoff (wave i338): it refreshes the
        ;; checkpoint with the last words of the run and settles the
        ;; handoff itself -- the model is never asked for a handoff it
        ;; can no longer afford (the journals of 2026-12-31: 36
        ;; responses whose calls died budget-refused carried 171K
        ;; output tokens, and six handoffs broke on the size limits at
        ;; death).  The calls of the crossing batch are not executed.
        (yeah-turn--settle-kernel-handoff turn new transport)
        nil)
       ((yeah-turn--output-budget-spent-p turn new)
        ;; The budget of the output tokens of the run is spent: the spend
        ;; of a run can be its thinking, and the run asks for the report
        ;; the same way the budget of the calls does.  The model reads the
        ;; refusal as the result of the call it asked for.  (Wave i118:
        ;; the silence that follows this refusal is answered with the
        ;; wrap-up demand of the budget -- see `yeah-turn--nudge-text'.)
        ;; Record the warning before the refusal: the nudge that answers
        ;; a later silence must know that the budget has already been
        ;; spent (wave i118).
        (setf (yeah-turn-output-warning-given turn) t)
        (yeah-turn--refuse-calls turn new transport answerer
                                 "the budget of the output tokens was spent"
                                (yeah-turn--output-report-text turn)
                                (yeah-turn-max-output turn)))
       ((yeah-turn--session-ceiling-spent-p turn new)
        ;; The session the run belongs to spent its ceiling of tokens
        ;; (wave i154): every run of the session pays into one sum, and
        ;; a session that keeps calling pays without an end.  The run
        ;; refuses the batch and asks for the report the same way the
        ;; budgets of the calls and of the output tokens do; the demand
        ;; rides the budget of the wrap-ups, and a model that never
        ;; reports ends the run as a failed run that names the ceiling.
        (yeah-turn--refuse-calls turn new transport answerer
                                 "the ceiling of the session tokens was spent"
                                 (yeah-turn--session-ceiling-text turn)
                                 (yeah-turn--session-ceiling turn)))
       ((and (yeah-turn-output-warning-given turn)
             (not (yeah-turn--batch-carries-exit-p new)))
        ;; The warning rode with the results the model already read, and
        ;; the model asked for another tool anyway (wave i119).  The
        ;; refusal is supervision, not a fault of the permission system:
        ;; it rides the budget of the demands, and the only work it lets
        ;; through is the work that ends the run -- `handoff' passes the
        ;; task to the next micro-run, `finish' ends it.  Control: set
        ;; `yeah-turn-output-warning-fraction' to zero so no warning is
        ;; ever given, or delete this branch, and the warning test of the
        ;; unit suite reds.
        (yeah-turn--refuse-calls turn new transport answerer
                                 "the output budget warned of its end"
                                 yeah-turn-handoff-demand
                                 nil))
       ((yeah-turn--settled-repeat-p turn new)
        ;; The run already answered this exact reading command, and no
        ;; call of the run changed the world in between: the answer is
        ;; in the context of the model, and a repeat of the question is
        ;; a repeat of the cost.  The live run of 2026-12-11 asked
        ;; `git log v0.11.0..HEAD' five times and paid a roundtrip for
        ;; every one.
        (yeah-turn--refuse-calls turn new transport answerer
                                 "a repeat of a command the run already answered"
                                 yeah-turn-bash-repeat-refusal
                                 nil))
       ((and (yeah-turn--batch-carries-finish-p new)
             (not (yeah-turn--delivered-text-p turn))
             (not (yeah-turn--finish-answer-of-batch new))
             (not (yeah-turn--repeated-short-answer-p turn))
             (not (yeah-turn--provider-shape-known-p turn))
             (not (and (yeah-turn-delivery-nudged turn)
                       (yeah-turn-delivery-synthesized turn))))
        ;; The run is about to end and the person has received no words:
        ;; the model composed its answer in thinking, and the finish
        ;; summary would report the answer instead of answering.  The
        ;; finish is refused with the truth -- the live session of
        ;; 2026-12-11 (session-2-e8ed40) ended three runs that way, and
        ;; each summary claimed a delivery the journal contradicts.  A
        ;; model that then writes its answer as text ends as it always
        ;; did; a model that finishes again without words has the final
        ;; block of its thinking delivered as the message, marked as
        ;; coming from thinking -- but only after the synthesis demand
        ;; (wave i84): the second finish without words is refused with
        ;; the words of the protocol, and a model that finishes a third
        ;; time without writing anything has said all it will say.
        (let* ((already-nudged (yeah-turn-delivery-nudged turn))
               ;; The synthesis demand and the last-resort delivery
               ;; both speak of a composition the thinking holds: the
               ;; ladder may climb only while the final block of the
               ;; thinking holds at least
               ;; `yeah-turn-delivery-thinking-min-chars' characters --
               ;; below the threshold the kernel repeats the first
               ;; refusal instead of promising a composition nobody
               ;; recorded.  The live session of 2026-12-13
               ;; (session-2-885f36) delivered a planning fragment of
               ;; 133 characters through the unguarded ladder.
               (composable (>= (length (yeah-turn--final-thinking turn))
                               (max 1 yeah-turn-delivery-thinking-min-chars))))
          (setf (yeah-turn-delivery-nudged turn) t)
          ;; The first wordless finish of a run whose thinking holds
          ;; the composition is the proof of the shape itself (wave
          ;; i188): the session remembers the model here, so the same
          ;; run delivers on its second wordless finish -- the
          ;; synthesis demand has nothing left to teach a model whose
          ;; composition already sits in its thinking -- and the next
          ;; run of the same model skips the ladder's asking.  The
          ;; delivery used to earn this memory only at the bottom of
          ;; the ladder (wave i116), and the models that compose in
          ;; thinking every run paid the discovery again and again --
          ;; the live session of 2026-12-19 (session-10-65c5a) ran
          ;; six of its seven turns that way.  A report that thinking
          ;; leaked clears the memory
          ;; (yeah-turn--forget-provider-shape), and the next run
          ;; earns the shortcut honestly.
          (when (and (not (yeah-turn--provider-shape-known-p turn))
                     (yeah-turn--answer-in-thinking-p turn))
            (yeah-turn--remember-provider-shape turn))
          (if (and already-nudged composable)
              (progn
                (setf (yeah-turn-delivery-synthesized turn) t)
                (yeah-turn--refuse-calls turn new transport answerer
                                         "the run delivered no answer text"
                                         (yeah-turn-delivery-synthesis-refusal)
                                         nil))
            (yeah-turn--refuse-calls turn new transport answerer
                                     "the run delivered no answer text"
                                     ;; The hint that the composition is
                                     ;; already in the thinking rides the
                                     ;; first refusal only when the volume
                                     ;; is really there (wave i147): a
                                     ;; promise of a composition nobody
                                     ;; wrote is the defect the ladder of
                                     ;; 2026-12-13 paid for.
                                     (if (yeah-turn--answer-in-thinking-p turn)
                                         (yeah-turn-delivery-refusal-with-thinking)
                                       yeah-turn-delivery-refusal)
                                     nil))))
       ((yeah-turn--tasks-done-p turn new)
        ;; Every task of the plan of the model is closed and the model asks
        ;; for another tool: the run refuses the call, and the model reads
        ;; the refusal as the result of it.
        (yeah-turn--refuse-calls turn new transport answerer
                                 "the list of the tasks of the run is done"
                                 (yeah-turn--tasks-text turn)
                                 nil))
       ((yeah-turn--micro-loop-p turn new)
        ;; The run reads files through bash one-liners and asks the
        ;; provider to come back for every next range of lines: the live
        ;; run of 2026-12-08 spent thirteen requests re-reading the same
        ;; eight lines.  The batch is refused with the word that names
        ;; the `read' tool, and the streak starts over, so a run that
        ;; heard the word is not refused again for reading one file.
        (setf (yeah-turn-bash-read-streak turn) 0)
        (yeah-turn--refuse-calls turn new transport answerer
                                 "a run of reading one-liners through bash"
                                 yeah-turn-bash-read-refusal
                                 nil))
       (t
        (yeah-turn--tick turn 'tool-call)
        (yeah-turn--dispatch-batch turn answerer new transport))))
     (t
      (setf (yeah-turn-pending-calls turn)
            (append (yeah-turn-pending-calls turn) (list new)))
      nil))))

(defun yeah-turn--dispatch-next (turn transport)
  "Dispatch the next batch of pending requests in TURN, on TRANSPORT."
  (let ((calls (car (yeah-turn-pending-calls turn))))
    (setf (yeah-turn-pending-calls turn)
          (cdr (yeah-turn-pending-calls turn)))
    (yeah-turn--dispatch-batch turn (yeah-turn-answerer turn) calls transport)))

(defun yeah-turn--deliver-results (batches steering &optional warning)
  "Deliver the results of BATCHES to the model of the turn.
STEERING is what the person said while the tools ran, and WARNING is
what the run tells the model about itself -- the near end of a budget;
both ride with the first result.  A result that its execution has not
bounded is folded with the limit of the kind of the call that made it
-- the fold and the limit the transcript of the run already read.  A
result that the execution already bounded travels whole: the registry
cut it to the smaller of the declared limit and the global one, and the
notice of the private artifact rides on the model text, so a second
fold would cut the notice and the tail the model is promised."
  (let ((batch-index 0)
        (clarification
         (concat (mapconcat (lambda (input)
                              (concat "\n\nUser clarification: "
                                      (plist-get input :prompt)))
                            steering "")
                 (if (and warning (stringp warning) (not (string-empty-p warning)))
                     (concat "\n\n" warning)
                   ""))))
    (dolist (batch batches)
      (let ((calls (car batch))
            (results (cdr batch))
            (index 0))
        (dolist (call calls)
          (let* ((result (aref results index))
                 (model-text (yeah-result-model-text result))
                 (continue (nth 2 call))
                 (delivered (if (plist-get result :truncated)
                                model-text
                              (yeah-context-fold
                               model-text
                               (yeah-context-result-limit-of
                                (yeah-tools-kind
                                 (yeah-turn--tool-name (nth 0 call)))))))
                (value (concat delivered
                               (if (zerop batch-index) clarification ""))))
            (when continue
              (funcall continue value)))
          (setq index (1+ index)))
        (setq batch-index (1+ batch-index))))))

(defun yeah-turn--continue-batch (turn)
  "Continue TURN after the tools it dispatched have settled.
The results of every batch that has settled are delivered to the model
together: the model continues when all of them are known.  Steering is
delivered only after the entire batch has settled."
  (unless (yeah-turn-done turn)
    (let ((steering (and (functionp (yeah-turn-steer-source turn))
                         (funcall (yeah-turn-steer-source turn) turn))))
      (dolist (input steering)
        (yeah-turn--write turn "steering"
                          (yeah-turn--context
                           turn nil (yeah-turn-turn-event-id turn))
                          :payload (plist-get input :prompt)))
	      (pcase (yeah-turn-state turn)
	       ('awaiting-user-permission
	        (yeah-turn--tick turn 'parallel-tool-end))
	       ('accumulating (yeah-turn--tick turn 'budget-ok))
	       ('compacting (yeah-turn--tick turn 'compact-done)))
      (yeah-turn--tick turn 'continue)
      (let ((answered nil)
            (pending (yeah-turn-pending-answer turn)))
        (when pending
          ;; The model already said its last word while the tools were
          ;; running.  That answer ends the run now; asking again would
          ;; only repeat it.
          (setf (yeah-turn-pending-answer turn) nil)
          (setq answered t)
          (yeah-turn--answer-text
           turn pending (yeah-turn-transport turn) (yeah-turn-answerer turn)))
        (cond
         (answered
          ;; The run ends with the answer of the model; the results of the
          ;; tools are of no use to anybody now.
          (setf (yeah-turn-pending-results turn) nil))
         ((yeah-turn-pending-calls turn)
          ;; A decision arrived while the results were being prepared: it
          ;; runs now, and the results of every batch reach the model
          ;; together.
          (yeah-turn--tick turn 'stream-end)
          (yeah-turn--tick turn 'tool-call)
          (yeah-turn--dispatch-next turn (yeah-turn-transport turn)))
         (t
          ;; The results of the tools go back to the model over the wire:
          ;; the continuation is a request of the model like the first
          ;; ask, and the journal says it started.  A run the provider
          ;; silenced on that leg is silence a reader can see, the same
          ;; rule that made the first ask visible.
          (yeah-turn--write
           turn "request-started"
           (yeah-turn--context turn)
           :turn_id (format "%s-turn-%d" (yeah-turn-id turn)
                            (max 1 (yeah-turn-turns turn))))
          (let* ((results (yeah-turn--take-results turn))
                 (warning (when (and (yeah-turn--output-warning-p turn)
                                     (not (yeah-turn-pending-calls turn)))
                            (setf (yeah-turn-output-warning-given turn) t)
                            (let ((text (yeah-turn--output-warning-text turn)))
                              (yeah-turn--write
                               turn "nudge"
                               (yeah-turn--context
                                turn nil (yeah-turn-turn-event-id turn))
                               :payload text
                               :budget (yeah-turn-max-output turn))
                              text)))
                 ;; The checkpoint of the output budget rides once with
                 ;; the delivery that follows the settle that wrote it
                 ;; (wave i323): the model reads the path of its state
                 ;; file while it still has the budget to act on it,
                 ;; before any refusal of the spent budget can end the
                 ;; run.  The path is consumed here: one notice per
                 ;; checkpoint.
                 (checkpoint-path (prog1
                                      (yeah-turn-output-checkpoint-path
                                       turn)
                                    (setf (yeah-turn-output-checkpoint-path
                                           turn)
                                          nil)))
                 (checkpoint (when checkpoint-path
                               (let ((text (yeah-turn--output-checkpoint-text
                                            checkpoint-path)))
                                 (yeah-turn--write
                                  turn "nudge"
                                  (yeah-turn--context
                                   turn nil (yeah-turn-turn-event-id turn))
                                  :payload text :path checkpoint-path
                                  :budget (yeah-turn-max-output turn))
                                 text)))
                 (drought (yeah-turn--write-drought-line turn))
                 (notice (cond ((and warning checkpoint)
                                (concat warning "\n\n" checkpoint))
                               (checkpoint checkpoint)
                               (t
                                (cond ((and warning drought)
                                       (concat warning "\n\n" drought))
                                      (warning warning)
                                      (drought drought)
                                      (t warning)))))
                 (steered steering))
            (yeah-turn--deliver-results results steered notice))))))))

;;;; Compaction

(defun yeah-turn--compaction-failed (turn reason)
  "Degrade TURN after the summary of the context did not arrive.
The run does not die because the model wrote no summary: the old outputs of
the tools are pruned from the projection that the model reads, the journal
says that the summary did not arrive, and the run goes on.  A second
failure ends the run, because the context of the run cannot be held any
more and a run that cannot go on says so.
REASON is the failure of the summary request, as the journal keeps it."
  (if (> (yeah-turn-compaction-failures turn) 0)
      (yeah-turn--fail
       turn
       (format "the context of the run overflowed twice and the model wrote no summary: %s"
               (yeah-turn--reason-text reason)))
    (setf (yeah-turn-compaction-failures turn)
          (1+ (yeah-turn-compaction-failures turn)))
    (yeah-turn--write turn "compaction-failed"
                      (yeah-turn--context turn)
                      :reason (yeah-turn--reason-text reason))
    (yeah-context-prune-session (yeah-turn-session turn))
    (when (eq (yeah-turn-state turn) 'compacting)
      (yeah-turn--continue-batch turn))))

(defconst yeah-turn--task-heading-limit 2000
  "How many characters of the question of the run the heading carries.
A question of a person is short; the limit is the guard against a prompt
that carries a file in it.")

(defun yeah-turn--compact-now (turn transport)
  "Compact the session of TURN, on TRANSPORT, and continue the run when it is done.
The summary is asked again when the provider dropped the request: a request
that the provider never answered is asked again (wave 48), and the summary
of the context is a request like any other.  The live measurement of
2026-12-01 lost a run of six minutes to a dropped summary, and the run of
the request of the model had asked again forty times before that."
  (yeah-compact-run-async
   (yeah-turn-session turn)
   (* 4 (yeah-turn-budget turn))
   transport
   (lambda (result info)
     (unless (yeah-turn-done turn)
       (cond
        ((plist-get result :error)
         (if (and (yeah-turn--retryable-p info)
                  (< (yeah-turn-compaction-retries turn)
                     yeah-turn-default-max-retries))
             ;; The provider dropped the request of the summary: it is asked
             ;; again, and the run waits for it.
             (progn
               (cl-incf (yeah-turn-compaction-retries turn))
               (yeah-turn--write turn "retry"
                                     (yeah-turn--context turn)
                                     :payload (format "the provider dropped the request of the summary of the context: %s"
                                                      (yeah-turn--reason-text
                                                       (plist-get result :error))))
               (yeah-turn--compact-now turn transport))
           (yeah-turn--compaction-failed turn (plist-get result :error))))
        ((eq (yeah-turn-state turn) 'compacting)
         (yeah-turn--continue-batch turn))
        (t
         ;; The run has moved on while the context was compacted.  The
         ;; summary is in the journal, and the run goes on its own way:
         ;; continuing it here would be a transition that the machine of
         ;; the run does not have.
         nil))))
   (lambda () (not (yeah-turn-done turn)))
   ;; The summarizer must know which question the run is answering: a
   ;; summary written from the work of an older run carries the goal of
   ;; that run, and the live run of 2026-12-01 answered the older goal
   ;; because the summary was the only carrier of a goal it could see.
   (when (stringp (yeah-turn-original-prompt turn))
     (yeah-context-cut (yeah-turn-original-prompt turn)
                     yeah-turn--task-heading-limit))))

(defun yeah-turn--compact-line (turn)
  "Return the estimated tokens the run of TURN compacts at.
The line sits the buffer share below the budget (wave i157): the fold
of the context happens while there is still room, not after the window
is cut.  A buffer fraction of zero restores the line at the budget
itself."
  (let ((budget (yeah-turn-budget turn))
        (share (max 0 (or yeah-context-compact-buffer-fraction 0))))
    (if (<= share 0)
        budget
      (max 0 (round (- budget (* budget share)))))))

(defun yeah-turn--maybe-compact (turn transport)
  "Compact the session of TURN, on TRANSPORT, when the line overflows.
The line is the budget minus the buffer of the context (wave i157):
the compaction answers the approach of the end, not the end itself."
  (if (yeah-context-overflow-p
       (yeah-context-project (yeah-turn-session turn))
       (yeah-turn--compact-line turn))
      (progn
        (yeah-turn--tick turn 'budget-overflow)
        (yeah-turn--compact-now turn transport))
    (yeah-turn--continue-batch turn)))

;;;; One batch through the scheduler

(defun yeah-turn--prepare-batch (turn answerer calls)
  "Return, for TURN and ANSWERER, one prepared slot per member of the batch.
CALLS is that batch, and each slot says what the tool is, what it is called
with, and whether it
may run: :refused names the reason it may not, :deferred names the
question that waits for the person."
  (mapcar (lambda (index)
            (yeah-turn--prepare turn answerer index (nth index calls)))
          (number-sequence 0 (1- (length calls)))))

(defun yeah-turn--split-slots (prepared)
  "Return (RUNNABLE . REFUSED) for the PREPARED slots.
REFUSED holds an (INDEX . REASON) pair per call that may not run; every
other slot may run, including the ones waiting for the person."
  (let ((runnable nil) (refused nil))
    (dolist (slot prepared)
      (if (plist-get slot :refused)
          (push (cons (plist-get slot :index) (plist-get slot :refused))
                refused)
        (push slot runnable)))
    (cons (nreverse runnable) (nreverse refused))))

(defun yeah-turn--handler (turn slot)
  "Return, for TURN, the handler of the tool of SLOT, once the slot may run.
A deferred call waits for the person's answer: the wire layer calls the
resume callback when the answer arrives, and the tool runs only if the
person allowed it.  An answer that arrived before the tool started is
applied at once.
The session of the turn is bound while the tool runs, so that a tool that
acts on the world of the run writes into the journal of this run."
  (lambda (args &optional done)
    (unless (yeah-turn-done turn)
      (if (plist-get slot :deferred)
          (if (plist-get slot :answered)
              (yeah-turn--run-or-refuse turn slot done (plist-get slot :answer))
            (setf (plist-get slot :continuation) done))
        (yeah-session-with (yeah-turn-session turn)
          (yeah-tools-dispatch (plist-get slot :name) args done))))))

(defun yeah-turn--call-spec (turn slot)
  "Return the scheduler call of SLOT for TURN.
The call carries the tool, its arguments, the handler, the concurrency the
tool asks for, the resource it touches and the limits it declares.
The resource is the declared lock of the call: the key is `:tool-resource'
and not `:resource', because the resource of the call in the domain of
the rights is the one that is computed from the arguments.
The limits are the ones the registry holds: `:timeout' is the upper
bound of the work of the call in seconds, and `:output-limit' is the
upper bound of its output in characters.  The call carries them, so that
the scheduler closes a call that crossed its bound and the model reads
the output that fits."
  (let* ((spec (plist-get slot :spec))
         (async (or (plist-get slot :deferred) (plist-get spec :async)))
         (handler (yeah-turn--handler turn slot)))
    ;; A synchronous call is timed at the call itself: the duration of
    ;; the work is a field of the journal, not a sum someone ran as a
    ;; script.  An asynchronous call settles later, where its own job
    ;; knows the time better than this wrapper does.
    (plist-put slot :sync-call (not async))
    (list :name (plist-get slot :name)
          :args (plist-get slot :args)
          :handler
          (if async
              handler
            (lambda (&rest args)
              (let ((started (float-time)))
                (prog1 (apply handler args)
                  (plist-put slot :duration-ms
                             (round (* 1000 (- (float-time) started))))))))
          :async async
          :mode (yeah-tools-concurrency spec)
          :tool-resource (yeah-tools-resource spec)
          :timeout (yeah-tools-timeout spec)
          :output-limit (yeah-tools-output-limit spec))))

(defun yeah-turn--finish-result (calls results)
  "Return the result of the `finish' member of the batch, for TURN.
CALLS is the batch and RESULTS its settled results, in the same order."
  (let ((finish nil) (i 0))
    (dolist (call calls)
      (when (equal "finish" (yeah-turn--tool-name (nth 0 call)))
        (setq finish (aref results i)))
      (setq i (1+ i)))
    finish))

(defun yeah-turn--handoff-result (calls results)
  "Return the result of the `handoff' member of the batch.
CALLS is the batch and RESULTS its settled results, in the same order."
  (let ((handoff nil) (i 0))
    (dolist (call calls)
      (when (equal "handoff" (yeah-turn--tool-name (nth 0 call)))
        (setq handoff (aref results i)))
      (setq i (1+ i)))
    handoff))

(defvar yeah-turn--handoff-fail-dyn 0
  "Dynamic copy of the run's handoff failure count at dispatch.
`yeah-turn--dispatch-batch' binds it from the turn around the
scheduler, so the handoff handler can read how many times this run
already failed to hand off and escalate its refusal text accordingly.
The value is bound, never set, by the handler (wave i121 notes).")

(defvar yeah-turn--output-budget-spent-dyn nil
  "Dynamic copy of the spent state of the output budget at dispatch.
`yeah-turn--dispatch-batch' binds it from the turn around the
scheduler, so the handoff tool can tell the spent budget from a live
one: at the spent budget the settlement of wave i179 replaces the
refusal of an oversized next step, because the model cannot fix
anything it is told to fix.  The value is bound, never set, by the
tool.")

(defvar yeah-turn--handoff-last-args-dyn nil
  "Dynamic copy of the run's last failed handoff arguments at dispatch.
`yeah-turn--dispatch-batch' binds it from the turn, so the handoff
handler can refuse a call that repeats a failed call byte for byte.
The value is bound, never set, by the handler.")

(defvar yeah-turn--quota-circuit-open-dyn nil
  "Dynamic copy of the quota circuit of the run at dispatch.
`yeah-turn--dispatch-batch' binds it from the turn, so a tool that
would start a child agent can refuse while every backend the run knows
has spent its quota: a child spawned into an open circuit spends the
same empty account and returns the same refusal.  The value is bound,
never set, by the tool.")

(defun yeah-turn--handoff-slot (prepared)
  "Return the handoff slot of the batch PREPARED, or nil."
  (cl-find-if (lambda (slot)
                (equal "handoff" (plist-get slot :name)))
              prepared))

(defun yeah-turn--handoff-depth (turn)
  "Return the micro-run depth the frozen input of TURN names, or 0.
The first run of a chain carries no depth: it is depth zero."
  (or (plist-get (plist-get (yeah-turn-input turn) :frozen)
                 :micro-run-depth)
      0))

(defun yeah-turn--settle-kernel-handoff (turn calls transport)
  "Settle the handoff of TURN itself from its checkpoint, kernel-authored.
The output budget of the run is spent (the caller checked
`yeah-turn--kernel-handoff-p') and CALLS is the batch the model brought
with its last answer: its calls are not executed.  The kernel refreshes
the checkpoint file with the last words of the run, journals the calls
it does not run, and authors the four fields of the handoff from the
checkpoint -- the model is never asked for a handoff it can no longer
afford (wave i338; the journals of 2026-12-31: 36 responses whose calls
died budget-refused carried 171K output tokens, six handoffs broke on
the size limits at death, and the state was written only after the
refusal).  An error of the kernel ends the run honestly as a failed
run; it never leaves the run waiting."
  (condition-case err
      (let ((output (yeah-turn-output-tokens turn))
            (budget (yeah-turn-max-output turn)))
        (setf (yeah-turn-output-warning-given turn) t)
        ;; The machine moves to the tools first: the batch the model
        ;; brought is answered by the kernel, and the handoff settles
        ;; the way every handoff settles -- post-decide, awaiting-tool,
        ;; accumulating, post-decide, handed-off.
        (yeah-turn--tick turn 'tool-call)
        ;; The checkpoint the settle at 65 percent wrote is refreshed
        ;; with the last words of the run; a run whose window was
        ;; jumped -- or whose budget never grew one -- gets the file
        ;; now (wave i338).
        (let* ((path (yeah-turn--write-output-checkpoint turn t))
               (summary
                (format "The output budget of the run was spent (%d of %d output tokens); the kernel settled this handoff from the checkpoint %s."
                        output budget path))
               (next-step
                (format "Read the checkpoint file and continue the task from its state: %s"
                        path))
               (state
                (format "The checkpoint file holds the last delivered message and the reasoning tail of the run: %s"
                        path))
               (risk
                "The checkpoint is a tail of the run, not a plan: verify the state in the working tree before building on it.")
               (call-id (format "kernel-handoff-%s" (yeah-turn-id turn)))
               (args (list summary next-step state risk))
               (result
                (let ((yeah-turn--output-budget-spent-dyn t)
                      (yeah-turn--handoff-fail-dyn
                       (yeah-turn-handoff-fail-count turn))
                      (yeah-turn--handoff-last-args-dyn
                       (yeah-turn-handoff-last-args turn)))
                  (yeah-handoff-tool summary next-step state risk)))
               (prepared
                (list (list :name "handoff"
                            :tool-call-id call-id
                            :args args
                            :kind "other"
                            :request-event-id
                            (yeah-turn-turn-event-id turn))))
               (kernel-calls
                (list (list (list :name "handoff") args nil)))
               (results (make-vector 1 result)))
          ;; The calls of the crossing batch are answered, not executed.
          (yeah-turn--journal-refused-calls
           turn calls
           "The call was not executed: the budget of the output tokens was spent, and the kernel settled the handoff of the run."
           "not-executed")
          (yeah-turn--settle-handoff
           turn transport kernel-calls prepared results)))
    (error
     (yeah-turn--fail
      turn
      (format "the kernel could not settle its own handoff: %s"
              (error-message-string err))))))

(defun yeah-turn--settle-handoff (turn transport calls prepared results)
  "End TURN with the handoff its batch carried.
CALLS is the batch, PREPARED its slots, RESULTS their settled results;
TRANSPORT is the road the compaction of the context asks.  The handoff
is a transition, not a failure: the run writes the handoff
event, ends in the terminal state `handed-off', and the controller of
the session queues the next micro-run from what the event carries.  A
second successful handoff of one run cannot happen -- the first ends
the run -- and a handoff whose call failed, a field over its limit,
does not end the run either: the model reads the error where it made
the call, corrects the fields, and hands off again (the live run of
2026-12-15 died exactly there -- a real model put its whole progress
into `next_step' and the limit answered).  The chain starts only from
a settled handoff, so an invalid one cannot continue it.  Control:
restoring the `yeah-turn--fail' in the failed branch reds the retry
test of the unit suite; removing the `handoff-given' check reds the
double-handoff test; making the event type unknown to the journal reds
the event test."
  (let* ((slot (yeah-turn--handoff-slot prepared))
         (call-id (and slot (plist-get slot :tool-call-id)))
         (result (yeah-turn--handoff-result calls results))
         (args (and slot (plist-get slot :args))))
    (cond
     ((and (>= (length args) 5) (nth 4 args))
      ;; A check_only call is a dry run, not an exit: the tool has
      ;; validated the fields and its answer travels like the result of
      ;; every ordinary tool -- no handoff event is written, no
      ;; handoff-given is set, and the run continues.  The fifth
      ;; argument alone does not decide: the registry pads the args of
      ;; a call that omitted check_only to the declared length, so the
      ;; truth of the argument itself is the test.
      (yeah-turn--tick turn 'tool-end)
      (yeah-turn--maybe-compact turn transport))
     ((yeah-turn-handoff-given turn)
      (yeah-turn--fail turn "the model called handoff twice in one run"))
     ((not (and slot args (>= (length args) 4)
                (yeah-result-success-p result)))
      ;; The tool refused the handoff and its error travels as the
      ;; result of the call: the run continues on the road every
      ;; refused call takes, and the model corrects the fields.  The
      ;; run counts the refusal: the next dispatch hands the handler
      ;; the count, and the error the model reads escalates -- the live
      ;; run of 2026-12-16 trimmed a field fourteen times before the
      ;; person stopped it.
      (cl-incf (yeah-turn-handoff-fail-count turn))
      (setf (yeah-turn-handoff-last-args turn) args)
      (yeah-turn--tick turn 'tool-end)
      (yeah-turn--maybe-compact turn transport))
     (t
      ;; The fold flushes before the boundary: the road the run thought
      ;; belongs to the run that thought it, not to the record that
      ;; hands the task on.
      (yeah-turn--flush-reasoning turn)
      (let* ((metadata (and (yeah-result-p result)
                            (plist-get result :metadata)))
             (handoff (and (listp metadata)
                           (plist-get metadata :handoff)))
             ;; The tool returns the fields it normalized; the raw
             ;; arguments are the fallback of a legacy result.  The
             ;; live session of 2026-12-30 died because the writer read
             ;; the raw arguments after the tool had compacted the
             ;; field: the event revalidated a next step the tool had
             ;; already settled.
             (summary (or (plist-get handoff :summary) (nth 0 args)))
             (next-step (or (plist-get handoff :next_step) (nth 1 args)))
             (state (or (plist-get handoff :state) (nth 2 args)))
             (risk (or (plist-get handoff :remaining_risk) (nth 3 args)))
            (depth (yeah-turn--handoff-depth turn))
            (parent (or (plist-get (yeah-turn-input turn) :id) "")))
        (yeah-turn--write
         turn "handoff"
         (yeah-turn--context turn call-id
                             (plist-get slot :request-event-id))
         :summary summary :next_step next-step :state state
         :remaining_risk risk :depth depth :parent_input_id parent)
        (setf (yeah-turn-handoff-given turn) t)
        (setf (yeah-turn-handoff-data turn)
              (list :summary summary :next_step next-step :state state
                    :remaining_risk risk :depth depth
                    :handoff-id call-id))
        (setf (yeah-turn-handoff-fail-count turn) 0)
        (setf (yeah-turn-handoff-fail-field turn) nil)
        (yeah-turn--tick turn 'tool-end)
        (yeah-turn--tick turn 'budget-ok)
        (yeah-turn--tick turn 'handoff)
        (yeah-turn--mark-done turn))))))

(defun yeah-turn--settle-batch (turn transport calls prepared runnable
                                      results refused settled)
  "Record the settled batch of TURN, on TRANSPORT, in the order of the batch.
PREPARED supplies stable ids and structured result details for every
tool-end, CALLS is the batch in that order, and RESULTS its settled results.
A batch that arrived while this one was running runs now, and the model sees
the results of every batch together."
  (let ((i 0))
    (dolist (slot runnable)
      (aset results (plist-get slot :index) (aref settled i))
      (setq i (1+ i))))
  (dolist (slot prepared)
    (let* ((index (plist-get slot :index))
           (result (aref results index))
           (fields
            (list :tool (plist-get slot :name)
                  :kind (plist-get slot :kind)
                  :ok (if (and (not (aref refused index))
                               (yeah-result-success-p result))
                          t
                        :false)
                  :payload (yeah-result-model-text result)))
           (details (yeah-result-details result)))
      (when details
        (setq fields (append fields (list :details details))))
      ;; The duration of a synchronous call and the exit of a job are
      ;; fields of the journal: a count taken from them is a count taken
      ;; from the schema, and a count taken from the payload by words is
      ;; a count that lies.
      (when (plist-get slot :duration-ms)
        (setq fields (append fields
                             (list :duration_ms
                                   (plist-get slot :duration-ms)))))
      (when (and details
                 (plist-get (plist-get details :metadata) :exit))
        (setq fields (append fields
                             (list :exit_code
                                   (plist-get (plist-get details :metadata)
                                              :exit)))))
      ;; The duration of a job is a field of the journal too: the settled
      ;; job knows how long it ran, and the wrapper of a synchronous call
      ;; timed its own path already.
      (when (and details
                 (plist-get (plist-get details :metadata) :duration))
        (setq fields (append fields
                             (list :duration_ms
                                   (plist-get (plist-get details :metadata)
                                              :duration)))))
      (apply #'yeah-turn--write
             turn "tool-end"
             (yeah-turn--context
              turn (plist-get slot :tool-call-id)
              (plist-get slot :request-event-id))
             fields)
      ;; The settled call teaches the repeat guard: a reading bash
      ;; command is remembered with the mutations of its moment, and a
      ;; call that may have written counts as one.
      (yeah-turn--note-settled-call turn slot)
      (yeah-turn--note-write-drought turn slot)
      (yeah-turn--remember-work turn (plist-get slot :name) result)))
  ;; Every call of the batch has settled and every call of it is logged:
  ;; the budget of the refusals is spent, and the run ends here.  The calls
  ;; that were refused are not the work, and the run must not ask the model
  ;; again for a call that the harness has already refused.
  (when (and (not (yeah-turn-done turn))
             (>= (yeah-turn-refusals turn) (yeah-turn-max-refusals turn)))
    (yeah-turn--end-on-refusals turn))
  (yeah-turn--release-calls turn calls)
  (setf (yeah-turn-pending-results turn)
        (append (yeah-turn-pending-results turn) (list (cons calls results))))
  ;; The checkpoint of the work budget rides after the batch that
  ;; crossed its share: the state file is written while the run still
  ;; holds the words, and a handoff that follows can name its path.
  (yeah-turn--maybe-budget-checkpoint turn)
  ;; The checkpoint of the output budget rides at the settle that
  ;; crossed its percent (wave i323), strictly before any refusal of
  ;; the next ask on the spent budget: the file exists while the run
  ;; still holds the words it would otherwise lose.
  (yeah-turn--maybe-output-checkpoint turn)
  (let ((finish (yeah-turn--finish-result calls results)))
    (cond
     (finish
      ;; A repeated short answer is the word the model chose: the
      ;; promotion rides before the finish record, so the journal
      ;; shows a delivery the finish carried (the message cannot be
      ;; double-written -- the promotion rides once per run).
      (yeah-turn--promote-repeated-short-answer turn)
      ;; The synthesis reads the final block of the thinking from the
      ;; records of the journal: the fold of the road is written out
      ;; first, so the delivered answer holds the road whole.  The live
      ;; session of 2026-12-11 (session-3-ba4315) stopped its answer at
      ;; the fold boundary -- mid-word -- and the buffered closing
      ;; paragraph left the journal as a stray record after the finish.
      (yeah-turn--flush-reasoning turn)
      (let* ((finish-slot
              (cl-find-if (lambda (slot)
                            (equal "finish" (plist-get slot :name)))
                          prepared))
             (finish-call-id
              (and finish-slot (plist-get finish-slot :tool-call-id)))
             (answer
              (and (yeah-result-p finish)
                   (let ((metadata (plist-get finish :metadata)))
                     (and (listp metadata)
                          (stringp (plist-get metadata :answer))
                          (not (string-empty-p (plist-get metadata :answer)))
                          (plist-get metadata :answer)))))
             (from-thinking
              (and (or (yeah-turn-delivery-nudged turn)
                       (yeah-turn--provider-shape-known-p turn))
                   (not answer)
                   (not (yeah-turn--delivered-text-p turn))
                   (not (yeah-turn--repeated-short-answer-p turn))
                   (>= (length (yeah-turn--final-thinking
                                turn finish-call-id))
                       (max 1 yeah-turn-delivery-thinking-min-chars)))))
        ;; The finish call carried the answer itself: the person reads
        ;; it as the message of the run, and the summary stays the
        ;; report of the journal.  The delivery rides before the finish
        ;; record, as every delivery does, and it rides once per run.
        ;; The gate is terminality, not presence (wave i353): any word
        ;; anywhere killed the answer before, and a plan sentence the
        ;; run wrote mid-road silenced a finish that carried the answer
        ;; -- the premature-finish shape of 2027-01-01 (remark-fix-1
        ;; and a study session, twice live) left the person reading the
        ;; narration.  A word stands between the answer and the person
        ;; only when it stands after the last executed tool-end of the
        ;; run (`yeah-turn--terminal-delivered-word-p'); a copy of the
        ;; answer beside such a word would read twice, so the gate
        ;; holds there, and a silent run delivers as it always did.
        (when (and answer
                   (not (yeah-turn--terminal-delivered-word-p
                         (yeah-session-records (yeah-turn-session turn))
                         (yeah-turn-id turn))))
          (yeah-turn--write turn "assistant-message"
                            (yeah-turn--context
                             turn nil (yeah-turn-turn-event-id turn))
                            :payload answer
                            :from-finish t))
        ;; The raw thought is not the answer, but a run whose message
        ;; channel stayed empty while its reasoning grew to an
        ;; answer-like volume is a run whose words ride the thinking
        ;; road: the kernel says so in the journal while it can still
        ;; act on the fact (wave i147) -- the death of the run, where
        ;; the exit writer speaks, is no longer the first place the
        ;; fact shows.
        (when (yeah-turn--answer-in-thinking-p turn)
          (yeah-turn--write turn "raw-thought"
                            (yeah-turn--context
                             turn nil (yeah-turn-turn-event-id turn))
                            :answer-in-thinking t))
        ;; The model was already told once that its finish carried no
        ;; words, and it finished again without writing any: the person
        ;; would leave with a summary that reports an answer they never
        ;; saw.  The final block of the thinking -- the words the model
        ;; composed as its answer -- is delivered as the message, marked
        ;; as coming from thinking, and the finish record says the same.
        (when from-thinking
          ;; The shape of the provider is proven: the session remembers,
          ;; and the next run skips the ladder's asking (wave i101).
          (yeah-turn--remember-provider-shape turn)
          (let ((composed (yeah-turn--composed-answer
                           turn finish-call-id)))
            (when (>= (length composed)
                      yeah-turn-delivery-min-text-chars)
              (yeah-turn--write turn "assistant-message"
                                (yeah-turn--context
                                 turn nil (yeah-turn-turn-event-id turn))
                                :payload composed
                                :from-thinking t))))
        (apply #'yeah-turn--write
               turn "finish"
               (if finish-slot
                   (yeah-turn--context
                    turn (plist-get finish-slot :tool-call-id)
                    (plist-get finish-slot :request-event-id))
                 (yeah-turn--context turn nil (yeah-turn-turn-event-id turn)))
               (append (list :summary (yeah-result-model-text finish))
                       (when answer (list :answer answer))
                       (when from-thinking (list :from-thinking t))
                       (when (yeah-turn-summary-promoted turn)
                         (list :from-summary t))))
        (yeah-turn--tick turn 'tool-end)
        (yeah-turn--tick turn 'budget-ok)
        (yeah-turn--tick turn 'no-tool-calls)
        (yeah-turn--mark-done turn)))
     ((yeah-turn--batch-carries-handoff-p calls)
      ;; The run ends as a transition: the handoff branch runs after the
      ;; finish branch, so a batch that carries both ends with the
      ;; answer -- a run cannot hand off and finish at once (wave i119).
      (yeah-turn--settle-handoff turn transport calls prepared results))
     ((yeah-turn-pending-calls turn)
      ;; A batch that arrived while this one was running waits no longer:
      ;; it runs now.  The state stays `awaiting-tool', and the results of
      ;; both batches reach the model together.
      (yeah-turn--dispatch-next turn transport))
     (t
      (unless (yeah-turn-done turn)
        (yeah-turn--tick turn 'tool-end))
      (yeah-turn--maybe-compact turn transport)))))

(defun yeah-turn--dispatch-batch (turn answerer calls &optional transport)
  "Dispatch the batch that the model brought, for TURN and ANSWERER.
CALLS is that batch, and it runs on TRANSPORT.
CALLS is that batch, and the turn continues when the tools have settled."
  (yeah-tools-with-registry (yeah-turn-tools-registry turn)
   (let* ((prepared (yeah-turn--prepare-batch turn answerer calls))
          (split (yeah-turn--split-slots prepared))
          (runnable (car split))
          (results (make-vector (length calls) nil))
          (refused (make-vector (length calls) nil)))
     (dolist (entry (cdr split))
       (aset refused (car entry) t)
       (aset results (car entry) (cdr entry)))
     (cl-incf (yeah-turn-calls turn) (length calls))
     ;; The model acted after a nudge that was paid for: the payment is
     ;; given back, because the budget of the nudges pays for the nudges
     ;; that no effect answered.
     (when (and (yeah-turn-nudge-unanswered turn)
                (> (yeah-turn-calls turn) (yeah-turn-nudge-calls turn)))
       (cl-decf (yeah-turn-nudge-spent turn))
       (setf (yeah-turn-nudge-unanswered turn) nil))
     (dolist (slot runnable)
       (let ((name (plist-get slot :name)))
         (unless (member name (yeah-turn-tools-used turn))
           (push name (yeah-turn-tools-used turn)))))
    (let ((yeah-process--current-run-id (yeah-turn-id turn))
          (yeah-run-context--facts (yeah-turn--facts turn))
          (yeah-turn--handoff-fail-dyn (yeah-turn-handoff-fail-count turn))
          (yeah-turn--output-budget-spent-dyn
           (yeah-turn--settlement-spent-p turn))
          (yeah-turn--handoff-last-args-dyn
           (yeah-turn-handoff-last-args turn))
          (yeah-turn--quota-circuit-open-dyn
           (and (yeah-turn-backends-exhausted turn) t)))
       (yeah-todo-with-run (yeah-turn-session turn) (yeah-turn-id turn)
         (yeah-scheduler-run
          (mapcar (lambda (slot) (yeah-turn--call-spec turn slot)) runnable)
          (lambda (settled)
            ;; The result of a batch is recorded here.  An error of the harness
            ;; must not escape into the sentinel of a process, where it would
            ;; kill the whole Emacs process: the run ends with the reason
            ;; instead, and the reason is bounded.
            (condition-case err
                (yeah-turn--settle-batch turn transport calls prepared runnable
                                         results refused settled)
              (error
               (yeah-turn--fail
                turn
                (format "the harness could not record the results of the tools: %s"
                        (error-message-string err))))))))))))

;;;; Supervision: nudges and the end that does not lie

(defun yeah-turn--acted-since-nudge-p (turn)
  "Return non-nil when the model called a tool since the last nudge of TURN.
The provider answers with an empty message after the tools of the model have
come back.  That silence is not the model refusing to act: the model has
acted, and the run must not spend its nudge budget on the noise."
  (> (yeah-turn-calls turn) (yeah-turn-nudge-calls turn)))

(defun yeah-turn--send-nudge (turn answer transport answerer spend &optional context)
  "Nudge the model of TURN after it answered ANSWER.
TRANSPORT carries the question to the provider, and ANSWERER answers the
requests of permission.
SPEND says whether the nudge spends the budget of the run: the budget pays
for the nudges that no effect answered.
CONTEXT names the road the nudge rides on: `refusal' is the demand the run
makes after a refusal of the budget of the output -- that nudge answers the
refusal, and it names the budget (wave i118)."
  (yeah-turn--tick turn 'nudge)
  (cl-incf (yeah-turn-nudges turn))
  (when (yeah-turn--silent-p answer)
    (cl-incf (yeah-turn-silent-nudges turn)))
  (when (and (not (yeah-turn--silent-p answer))
             (not (yeah-turn--plan-p answer)))
    ;; The answer reported a result and did not call `finish': it is the
    ;; answer that a supervised run nudges into the call that ends it.
    (cl-incf (yeah-turn-result-nudges turn)))
  (when spend
    (cl-incf (yeah-turn-nudge-spent turn))
    ;; Only the nudge that answered a plan of the model may be paid back.
    ;; A plan is the announcement of a step that is not taken yet, and the
    ;; model that takes the step has answered the nudge: the budget of the
    ;; nudges pays for the nudges that no effect answered.  A nudge that
    ;; answered a result is not paid back: a model that calls a tool and
    ;; then reports the result in words, over and over, is a model that does
    ;; not end its work, and the budget of the nudges is what ends it.
    (when (yeah-turn--plan-p answer)
      (setf (yeah-turn-nudge-unanswered turn) t)))
  (setf (yeah-turn-nudge-calls turn) (yeah-turn-calls turn))
  (let ((nudge (yeah-turn--nudge-text turn answer context)))
    (yeah-turn--write turn "nudge"
                      (yeah-turn--context
                       turn nil (yeah-turn-turn-event-id turn))
                      :payload nudge)
    (yeah-turn--ask turn nudge transport answerer)))

(defun yeah-turn--counted (n noun)
  "Return N NOUN with the plural that fits N."
  (format "%d %s%s" n noun (if (= n 1) "" "s")))

(defun yeah-turn--unfinished-payload (turn)
  "Return the payload of the `unfinished' record of TURN.
It names what the model did: how many times it answered with an empty
message, how many times it reported a result without calling `finish', how
many times it described its next step, how many tools the run called, and
whether the run had an effect at all.  A record that says `without an effect'
when the run called its tools is a false record."
  (let* ((empty (yeah-turn-silent-nudges turn))
         (results (yeah-turn-result-nudges turn))
         ;; The demands for the report are nudges too, and they are not the
         ;; model describing its next step: they are counted apart, so that
         ;; the record of the run says what the model did.
         (plans (- (yeah-turn-nudges turn) empty results
                   (yeah-turn-wrap-ups turn)))
         (calls (yeah-turn-calls turn))
         (parts (delq nil
                      (list (when (> empty 0)
                             (format "the model answered with an empty message %s"
                                     (yeah-turn--counted empty "time")))
                            (when (> results 0)
                             (format (concat "the model reported a result without "
                                             "calling `finish' %s")
                                     (yeah-turn--counted results "time")))
                            (when (> plans 0)
                             (format "the model described its next step %s"
                                     (yeah-turn--counted plans "time")))))))
    (if (null (yeah-turn-tools-used turn))
        (format "%s and the run ended without an effect"
                (string-join parts ", "))
      (format "%s, called %s, and the run never finished"
              (string-join parts ", ")
              (yeah-turn--counted calls "tool")))))

(defun yeah-turn--finish-assisted (turn answer)
  "End TURN with the ANSWER the model reported as its summary.
The run is completed, and the journal says the call was the harness's:
the finish record carries `assisted'.  A run that ends this way did the
work, reported it in words, and never called `finish' -- the live run of
2026-12-04 morning of the third run made its analysis and spent every
nudge; a failed verdict would have thrown the report away, and a plain
finish would have claimed a call the model never made."
  (yeah-turn--write turn "finish"
                    (yeah-turn--context
                     turn nil (yeah-turn-turn-event-id turn))
                    :summary answer
                    :assisted t)
  (yeah-turn--tick turn 'no-tool-calls)
  (yeah-turn--mark-done turn))

(defun yeah-turn--refusal-payload (turn)
  "Return the payload that names the refusals of TURN.
The payload says how many calls the permission system refused, which tool
was refused the last time, and why it was refused: a run that ends on a
refusal must say what stopped it."
  (let ((last (yeah-turn-last-refusal turn)))
    (format "the run called a refused tool %s: `%s' was refused (%s)"
            (yeah-turn--counted (yeah-turn-refusals turn) "time")
            (or (plist-get last :tool) "a tool")
            (or (plist-get last :reason) "the rules said no"))))

(defun yeah-turn--end-on-refusals (turn)
  "End TURN when the budget of the refusals is spent.
The run ends as a failed run: the refusal of the harness is not the work,
and a run that calls the same refused tool again and again does the work
never.  The record names the tool that was refused and why it was refused,
so that the reader of the journal sees the cause and not only the verdict."
  (yeah-turn--write turn "unfinished"
                    (yeah-turn--context
                     turn nil (yeah-turn-turn-event-id turn))
                    :payload (yeah-turn--refusal-payload turn)
                    :reason "the budget of the refusals was spent")
  (yeah-turn--fail turn "the budget of the refusals was spent"))

(defun yeah-turn--supervised-p (turn)
  "Return non-nil when the run of TURN is supervised.
A supervised run ends through the `finish' tool: a text answer alone is not a
completion, and the run nudges the model into the call that ends it.  A run
that asked for no supervision at all ends on the word of the model, because
there is nobody to nudge it."
  (> (yeah-turn-max-nudges turn) 0))

;;;; The answer of the model

(defun yeah-turn--answer-text (turn answer transport answerer)
  "Handle a text ANSWER of the model in TURN: record, nudge, or end the run.
A plan, an answer that says nothing, and a result that no tool backs, are
nudged into the action; a supervised run ends through `finish' and not through
talk, so a text answer of a supervised run is never a completion.  A run that
spent its nudge budget without an effect ends as a failed run: it did not do
the work, and it must not look as if it had.

The budget pays for the nudges that no effect answered.  A provider that
answers with an empty message after the tools of the model have come back
does not spend it: the model has acted, and a run that works must not be
ended by the noise of the provider."
  ;; The record names what the text is for the person (wave i83).  The
  ;; judgement the run is about to make decides the name: a text the
  ;; run nudges -- a plan, a silence, a premature result -- is noise on
  ;; the road, and the live session of 2026-12-11 answered that way
  ;; with the single letter `Ж' while the whole answer was still ahead
  ;; of the run: it is journaled as `stray-text' and travels no wire.
  ;; A text the run accepts -- the answer of an unsupervised run, the
  ;; report the harness finishes on the model's behalf -- is the
  ;; answer, however short it is, and a substantial text the run
  ;; nudges -- a plan of the next step the person may read -- is a
  ;; message still: both are journaled as `assistant-message'.  Only
  ;; the stray below the substance threshold is noise: it is journaled
  ;; as `stray-text' and travels no wire.
  (let* ((silent (yeah-turn--silent-p answer))
         (acted (and silent (yeah-turn--acted-since-nudge-p turn)))
         (premature (or (yeah-turn--plan-p answer)
                        ;; The journal block classifies with the same
                        ;; ear as the decision: a short answer repeated
                        ;; across asks is the word of the model, and no
                        ;; clause below may call it premature here
                        ;; either -- the journal of the second word is
                        ;; the fact the promotion reads.
                        (and (not (yeah-turn--repeated-short-answer-p turn))
                             (or silent
                                 (null (yeah-turn-tools-used turn))
                                 (yeah-turn--supervised-p turn)))))
         (nudged (or (and acted premature)
                     (and (< (yeah-turn-nudge-spent turn)
                             (yeah-turn-max-nudges turn))
                          premature))))
    ;; The road counts its strays: the same short word on two asks
    ;; and more is the deliberate answer of the model, and the
    ;; promotion of the delivery guards journals it as the message of
    ;; the run (wave short-answer-delivery).  The count rides before
    ;; the record: the record of this ask is the fact the count reads.
    (let ((short (and (not (yeah-turn--substance-p answer))
                      (not (string-empty-p (string-trim answer))))))
      (when short
        (let* ((text (string-trim answer))
               (count (1+ (alist-get text
                                     (yeah-turn-short-message-seen turn)
                                     0 nil 'equal))))
          (setf (yeah-turn-short-message-seen turn)
                (cons (cons text count)
                      (cl-remove text
                                 (yeah-turn-short-message-seen turn)
                                 :test 'equal :key #'car)))))
      (apply #'yeah-turn--write turn
             (if (and nudged (not (yeah-turn--substance-p answer)))
                 "stray-text"
               "assistant-message")
             (yeah-turn--context
              turn nil (yeah-turn-turn-event-id turn))
             :payload answer
             (when (and nudged (not (yeah-turn--substance-p answer)))
               (list :road "answer")))))
  (if (and (yeah-turn--silent-p answer)
           (= (yeah-turn-max-nudges turn) 0))
      ;; Without supervision there is no nudge to give, and an answer that
      ;; says nothing is no answer at all: the run fails instead of ending
      ;; as if the work were done.
      (yeah-turn--fail turn
                       "the model answered with an empty message and the run is not done")
    (let* ((silent (yeah-turn--silent-p answer))
           (acted (and silent (yeah-turn--acted-since-nudge-p turn)))
           (premature (or (yeah-turn--plan-p answer)
                          ;; A short answer the model repeated across its
                          ;; asks is its word, not a plan and not a
                          ;; premature result: the run heard it, the
                          ;; promotion of the delivery journals it as the
                          ;; message, and no clause below may demand the
                          ;; `finish' ritual over it.  The live control of
                         ;; 2026-12-16 caught the fix half-applied twice:
                         ;; the journal block was exempt while the decision
                         ;; was not, and the no-tools clause still fired
                         ;; over the repeated word.
                         ;; The no-tools clause is gone from the demand
                         ;; below: an answer of substance from a run that
                         ;; never called a tool is the answer -- the
                         ;; greeting and the liveness check are work that
                         ;; needs no tools, and the nudge over them burns
                         ;; requests on nothing (the live sessions of
                         ;; 2026-12-19: «hi» and «привет» took three
                         ;; requests each, and «жив» took three turns).
                         (and (not (yeah-turn--repeated-short-answer-p turn))
                              (or silent
                                  (and (null (yeah-turn-tools-used turn))
                                       (not (yeah-turn--substance-p answer)))
                                  (and (yeah-turn-tools-used turn)
                                       (yeah-turn--supervised-p turn)))))))
      (yeah-turn--tick turn 'stream-end)
      (cond
       ((and acted premature)
        ;; The provider is noisy and the model has acted since the last
        ;; nudge: the run asks again, and the noise does not spend the
        ;; budget.  A silence after a refusal of the output budget is
        ;; not the noise of a working provider: the model has no tokens
        ;; left, and the nudge must demand the wrap-up, not more work
        ;; (wave i118).
        (if (and (yeah-turn--silent-p answer)
                 (yeah-turn-output-warning-given turn)
                 (>= (yeah-turn-output-tokens turn)
                     (yeah-turn-max-output turn)))
            ;; The budget is spent, not merely near its end: the model
            ;; cannot start more work, so this silence asks for the
            ;; wrap-up and names the numbers (wave i118).
            (yeah-turn--send-nudge turn answer transport answerer nil 'refusal)
          (yeah-turn--send-nudge turn answer transport answerer nil)))
       ((and (< (yeah-turn-nudge-spent turn) (yeah-turn-max-nudges turn))
             premature)
        (yeah-turn--send-nudge turn answer transport answerer t))
       ((and (> (yeah-turn-max-nudges turn) 0) premature)
        ;; A supervised run that ends without the model finishing must
        ;; say what happened to it.  A model that reported a result in
        ;; words gets the harness's hand: the report becomes the summary,
        ;; the journal says the call was assisted, and the run is
        ;; completed -- the live run of 2026-12-04 morning did the work
        ;; and never called `finish'.  A model that only described its
        ;; next step still ends as a failed run: there is no result to
        ;; finish with, and ending as if there were would be a false
        ;; success.
        (if (and yeah-turn-finish-assisted
                 (> (yeah-turn-result-nudges turn) 0)
                 (yeah-turn-tools-used turn)
                 (not (yeah-turn--silent-p answer))
                 (not (yeah-turn--plan-p answer)))
            (yeah-turn--finish-assisted turn answer)
          (if (yeah-turn--thinking-bottom-p turn)
              ;; The model answered only with its thinking: the nudge
              ;; budget is spent, the content channel stayed silent, and
              ;; the composition sits whole in the final block of the
              ;; reasoning.  The bottom of the delivery ladder delivers
              ;; it -- a run that holds its words does not end without
              ;; them (wave i96; the live session of 2026-12-12,
              ;; session-2-de7533).
              (yeah-turn--deliver-thinking-bottom turn)
            (yeah-turn--write turn "unfinished"
                              (yeah-turn--context
                               turn nil (yeah-turn-turn-event-id turn))
                              :payload (yeah-turn--unfinished-payload turn)
                              :reason "the nudge budget was spent")
            (yeah-turn--tick turn 'error)
            (yeah-turn--mark-done turn))))
       (t
        ;; A short answer the model repeated across its asks is its
        ;; word: the promotion journals it as the message before the
        ;; run ends, so the person holds the word and not a silence.
        (yeah-turn--promote-repeated-short-answer turn)
        (yeah-turn--tick turn 'no-tool-calls)
        (yeah-turn--mark-done turn))))))

(defun yeah-turn--write-reasoning (turn text)
  "Write the bounded reasoning TEXT of TURN into the journal."
  (yeah-turn--write
   turn "reasoning"
   (yeah-turn--context turn nil (yeah-turn-turn-event-id turn))
   :payload (yeah-turn--reasoning-text text)))

(defconst yeah-turn-reasoning-fold-limit 512
  "Characters of unseen reasoning the fold holds before one record.
The live stream of 2026-12-09 wrote 25,618 reasoning records of 19.3
characters on average -- 97% of the journal of one session, twenty
times the words themselves in record overhead.  The fold writes the
road in records of this size instead, and the end of the stream or of
the run flushes the tail, so the journal keeps the road whole in a
few records, not one record per word.")

(defun yeah-turn--flush-reasoning (turn)
  "Write the buffered reasoning of TURN into the journal.
The fold holds the deltas until they reach a record size; the buffer
goes out in slices of `yeah-turn-reasoning-limit' at most, so a long
tail keeps the whole road instead of a cut marker."
  (let ((buffer (yeah-turn-reasoning-buffer turn)))
    (when (> (length buffer) 0)
      (setf (yeah-turn-reasoning-buffer turn) "")
      (while (> (length buffer) 0)
        (let* ((size (min yeah-turn-reasoning-limit (length buffer)))
               (slice (substring buffer 0 size)))
          (setq buffer (substring buffer size))
          (yeah-turn--write-reasoning turn slice))))))

(defun yeah-turn--reasoning-unseen (seen text)
  "Return the part of TEXT that the road SEEN does not hold yet.
A road that extends SEEN gives its tail; a road that overlaps the end
of SEEN gives what is past the overlap; a road that neither extends
nor overlaps is unseen whole."
  (cond ((string-prefix-p seen text t)
         (substring text (length seen)))
        ((string-empty-p seen) text)
        (t
         (or (cl-loop
              for cut from (min (length seen) (length text)) downto 1
              when (string-prefix-p (substring seen (- (length seen) cut))
                                    text t)
              return (substring text cut))
             text))))

(defun yeah-turn--write-reasoning-seen (turn text)
  "Write the part of the reasoning TEXT of TURN that is not written yet.
A streamed request hands the run the road in pieces while the model
writes it, and hands it the whole road again when the request ends;
both reach this writer.  The text the run has already written is
remembered on the run, and a piece that extends or overlaps it writes
only what is new: the journal keeps the road once, and a client that
shows it sees it while it is written.  The unseen piece lands in the
fold of the run, and the journal takes it in records of
`yeah-turn-reasoning-fold-limit' characters -- the live session of
2026-12-09 held 25,618 reasoning records for one session of work, and
the fold is what keeps the next one readable."
  (if (not (stringp text))
      ;; The sentinel `(reasoning . t)' says the block ended: there is
      ;; no text in it, and the fold writes what it still holds.
      (yeah-turn--flush-reasoning turn)
    (let* ((seen (yeah-turn-reasoning-seen turn))
           (rest (yeah-turn--reasoning-unseen seen text)))
      (setf (yeah-turn-reasoning-seen turn)
            (concat seen rest))
      (when (> (length rest) 0)
        (setf (yeah-turn-reasoning-buffer turn)
              (concat (yeah-turn-reasoning-buffer turn) rest))
        (when (>= (length (yeah-turn-reasoning-buffer turn))
                  yeah-turn-reasoning-fold-limit)
          (yeah-turn--flush-reasoning turn))))))

(defun yeah-turn--reasoning-text (text)
  "Return the reasoning TEXT bounded by `yeah-turn-reasoning-limit'.
The road to the answer is cut only at its own bound, and the cut says
how much of the road is left: a reader of the journal and a client that
renders Thinking see the same bounded text."
  (if (> (length text) yeah-turn-reasoning-limit)
      (concat (substring text 0 yeah-turn-reasoning-limit)
              (format "… [%d characters more]"
                      (- (length text) yeah-turn-reasoning-limit)))
    text))

(defun yeah-turn--answer (turn answer answerer &optional transport info)
  "Handle the model's ANSWER in TURN.  The ANSWERER answers requests."
  (unless (yeah-turn-done turn)
    ;; The provider answered: the run does not wait for it any more.  A run
    ;; that was waiting for a provider that was busy goes back to the state
    ;; in which it asks the model.
    (when (eq (yeah-turn-state turn) 'blocked-on-rate)
      (yeah-turn--tick turn 'rate-relief))
    ;; The model of the request is named once, when the transport that
    ;; ran on it reports it: the binding of the session's model is gone by
    ;; the time the run ends, and a summary that falls back to the global
    ;; model of the service names a model that never answered.
    (when (and (listp info) (stringp (plist-get info :yeah-model)))
      (setf (yeah-turn-request-model turn)
            (plist-get info :yeah-model)))
    ;; The finish reason of the response (wave i354): the transport
    ;; normalized it to a string or nil, and the nil resets the word of
    ;; the previous response -- the decision reads the word of THIS
    ;; response only.
    (when (listp info)
      (setf (yeah-turn-last-stop-reason turn)
            (plist-get info :yeah-stop-reason)))
    ;; The usage of the request is written once.  The transport hands the
    ;; info of the request to every shape of it: the reasoning of the
    ;; model, the answer that follows it, the text it writes, the tool it
    ;; calls and the empty message after the batch of the tools all carry
    ;; the same numbers, and the shapes of one response are not many
    ;; requests.  The run writes the usage when numbers it has not written
    ;; arrive: a conversation that does not grow is not a new request, and
    ;; the journal bills the request, not the shapes of it.
    (when (and (listp info)
               (plist-get info :yeah-usage)
               (not (yeah-answer-road-p answer)))
      (let* ((reported (plist-get info :yeah-usage))
             (input (plist-get reported :input))
             (output (plist-get reported :output))
             (cache (plist-get reported :cache))
             (cached (plist-get reported :cached))
             (reason (plist-get info :yeah-stop-reason))
             ;; The model the transport actually served for this request
             ;; (wave i295): the report of this answer first, the last
             ;; report of the turn next.  The name of the configuration is
             ;; never a candidate -- on a fallback the configured model
             ;; did not answer, and "I am qwen4-max" is a fact about the
             ;; configuration, not about the weights that served.  A
             ;; transport that never names its model leaves the field out:
             ;; the journal attests what it knows, not what it guesses.
             (served (or (let ((m (plist-get info :yeah-model)))
                           (and (stringp m) (not (string-empty-p m)) m))
                         (and (stringp (yeah-turn-request-model turn))
                              (not (string-empty-p
                                    (yeah-turn-request-model turn)))
                              (yeah-turn-request-model turn))))
             (numbers (list input output cache cached)))
        (when (and (or (numberp input) (numberp output))
                   (not (equal numbers (yeah-turn-last-usage turn))))
          (setf (yeah-turn-last-usage turn) numbers)
          (apply #'yeah-turn--write
                 turn "usage"
                 (yeah-turn--context
                  turn nil (yeah-turn-turn-event-id turn))
                 (append (list :input (if (numberp input) input 0)
                               :output (if (numberp output) output 0))
                         (when served (list :model served))
                         (when (numberp cache) (list :cache cache))
                         (when (numberp cached) (list :cached cached))
                         (when (stringp reason)
                           (list :finish-reason reason))))
          (cl-incf (yeah-turn-input-tokens turn) (if (numberp input) input 0))
          (cl-incf (yeah-turn-output-tokens turn) (if (numberp output) output 0))
          (let ((usage (yeah-context-usage
                        (yeah-context-project (yeah-turn-session turn)))))
            ;; The calibration learns from the same text the measure speaks
            ;; of: the window the model reads, and not the estimate of the
            ;; records as they are.  The two scales differ by the fold and
            ;; by the records the window drops, and a calibration of one
            ;; scale against the other teaches the measure of the context a
            ;; number that is not its own.
            (yeah-context-calibrate
             (or (plist-get usage :window)
                 (plist-get usage :folded-estimated)
                 (plist-get usage :estimated))
             info)))))
    (unless (and (consp answer) (eq (car answer) 'error))
      ;; The provider answered: the budget of the retries is fresh again.
      (setf (yeah-turn-retries turn) 0))
    (cond
     ((stringp answer)
      (if (yeah-loop-transition-p (yeah-turn-state turn) 'stream-end)
          (yeah-turn--answer-text turn answer transport answerer)
        ;; A late answer: the machine is waiting for tools, and this text
        ;; does not belong to the state it is in.  It waits for the tools
        ;; to settle and ends the run then, instead of breaking it.
        (setf (yeah-turn-pending-answer turn) answer)
        nil))
	     ((and (consp answer) (memq (car answer) '(reasoning tool-result)))
	      ;; The reasoning is not the answer, but it is part of the visible
	      ;; run: the person sees the road the model took, and a client can
	      ;; render it as Thinking. A chunk is bounded because a provider may
	      ;; hand back a long explanation; the journal keeps records, not
	      ;; conversations.
	        (when (eq (car answer) 'reasoning)
	          (yeah-turn--write-reasoning-seen
	           turn (cdr answer)))
	      nil)
     ((and (consp answer) (eq (car answer) 'tool-call))
      (yeah-turn--take-calls turn answerer transport (cdr answer) info))
     ((and (consp answer) (eq (car answer) 'error))
      (let ((reason (cdr answer)))
        (cond
         ;; A spent quota of an account is not a dropped request: no ask
         ;; returns the quota, so the retry road is closed for it.  The
         ;; fallback road is open -- the owner decided that an agent with
         ;; another backend does not fall (2026-12-05) -- and without a
         ;; spare backend the run says why it stopped.
         ((yeah-turn--quota-failure-p info)
          (yeah-turn--fall-back turn reason transport answerer info))
         ((and (yeah-turn--retryable-p info)
               (< (yeah-turn-retries turn) (yeah-turn-max-retries turn)))
          ;; The provider dropped the request, and it is asked again: the
          ;; model is told what the run has done (wave 47), so the retry
          ;; continues the work instead of starting it over.
          (yeah-turn--retry turn reason transport answerer
                             (yeah-turn--status-code info) info)
          nil)
         ((and (yeah-turn--retryable-p info)
               (yeah-turn--fallback-model turn))
          ;; The budget of the retries of this backend is spent, and the
          ;; run has a model of another backend to ask: the owner decided
          ;; that a run the provider silenced is a failure of the agent,
          ;; and the agent that switches backends does not fall.
          (yeah-turn--fall-back turn reason transport answerer info))
         (t
          (yeah-turn--fail turn (format "%s" reason)
                           (yeah-turn--failure-class info))))))
     (t
      (yeah-turn--fail turn (format "the model answered with %S" answer))))))

(defcustom yeah-turn-plan-regexp
  "\\b\\(?:I'll\\|I will\\|Let me\\|Now I'll\\|Next I\\|I'm going to\\|I am going to\\|Сейчас я\\|Теперь я\\|Далее я\\|Сначала я\\|Прочитаю\\|Изучу\\|Посмотрю\\|Проверю\\|Напишу\\|Исправлю\\|Запущу\\|Собираюсь\\)"
  "Regexp matching an answer that only announces the next step.
A model that says `I'll read the file' has not done anything yet.  Such
an answer is a plan, not a result: the run nudges it into the action.
An answer that reports what was done is not a plan and ends the run."
  :type 'string
  :group 'yeah-turn)

(defun yeah-turn--plan-p (answer)
  "Return non-nil when ANSWER only announces the next step."
  (and (stringp answer)
       (not (string-blank-p answer))
       (string-match-p yeah-turn-plan-regexp answer)))

(defun yeah-turn--silent-p (answer)
  "Return non-nil when ANSWER is empty to the last character.
An empty answer is not a result: the model has not advanced, and a run that
takes it for a result ends without the effect and looks done."
  (and (stringp answer)
       (string-blank-p answer)))

(defun yeah-turn--task-heading (turn)
  "Return the heading that pins the question TURN answers, or nil.
The heading is not part of the window of the run: the work of the run
competes for the window and the newest work wins it, and the live run of
2026-12-01 lost the question of the person to twenty-four tool results.
The question is the one thing that is never the work, so it travels
outside the window and is evicted never."
  (let ((task (yeah-turn-original-prompt turn)))
    (when (and (stringp task) (not (string-blank-p task)))
      (concat "The task you are answering:\n\n"
              (yeah-context-cut task yeah-turn--task-heading-limit)
              "\n\nAnswer THIS task; do not fall back to a task of an older run.\n\n"
              ;; The budget of the calls travels with the question: a model
              ;; that knows that the budget is nearly spent gathers what it
              ;; has and reports, and a model that does not know it explores
              ;; until the run asks it for the report.
              (when (> (yeah-turn-max-calls turn) 0)
                (format "Budget of the calls of this run: %d; spent: %d.\n\n"
                        (yeah-turn-max-calls turn)
                        (yeah-turn-calls turn)))))))

;;;; The transcript and the memory of the work

(defun yeah-turn--transcript (turn)
  "Return the transcript of the run of TURN for the model.
The transcript is what the model has not seen: every request of the harness
starts a fresh conversation, and a model that is not told what the run has
already done starts the task over.  The transcript is a projection of the
journal, and the journal keeps the plain messages it was written with.

The projection is the compacted view of the session: the summary that the
last compaction wrote, and the records that came after it.  The summary is
the memory of the run, and it stays whatever the run did after it: a
transcript of the recent records alone forgets the work of the run as soon
as the run called a dozen more tools, and the summary of the compaction is
then a record of the journal that nobody reads.

The entries and their window are the projection of the context
\(`yeah-context-transcript-entries'), and the measure of the context counts
the same text: the model reads what the measure counts."
  (let ((entries (yeah-context-transcript-entries
                  (yeah-session-project (yeah-turn-session turn)))))
    (when entries
      (concat "This is what has been done in this run so far:\n\n"
              (string-join entries "\n\n")
              "\n\nDo not start the work over: continue from here.\n\n"
              (yeah-turn--task-heading turn)))))

(defun yeah-turn--unused-tools (turn)
  "Return the tools of TURN's registry that this run has not called yet."
  (let* ((registry (yeah-turn-tools-registry turn))
         (names (if registry
                    (yeah-tools-with-registry registry (yeah-tools-names))
                  (yeah-tools-names)))
         (used (yeah-turn-tools-used turn)))
    (seq-remove (lambda (name) (member name used)) names)))

(defconst yeah-turn--work-state-limit 3
  "How many results of the tools the nudge that follows a silence carries.
Three results are enough to show what the run has done; more of them would
crowd out the instruction to continue.")

(defun yeah-turn--remember-work (turn name result)
  "Remember that the tool NAME of TURN returned RESULT.
The state of the work is what the nudge that follows a silence of the model
carries: a model that is told to call a tool it has already called starts
the work over.  The state of the work is the work of the last calls: the
three results that came last, and not the three that came first.  The live
run of 2026-12-01 was nudged with the state of the first minute of a run of
eighteen minutes, and the model could not tell where the work stood."
  (push (cons name (yeah-result-model-text result))
        (yeah-turn-work-state turn))
  (setf (yeah-turn-work-state turn)
        (take yeah-turn--work-state-limit (yeah-turn-work-state turn))))

(defun yeah-turn--shorten (text)
  "Return TEXT cut to a length that a nudge can carry."
  (if (and (stringp text) (> (length text) 400))
      (concat (substring text 0 400) " [...]")
    (or text "")))

(defun yeah-turn--work-state-text (turn)
  "Return, for TURN, the text of what this run has already done, for the model."
  (let ((state (yeah-turn-work-state turn)))
    (if (null state)
        ""
      (concat "You have already called these tools, with these results:\n"
              (mapconcat
               (lambda (entry)
                 (format "  %s -> %s" (car entry)
                         (yeah-turn--shorten (cdr entry))))
               (reverse state)
               "\n")
              "\n"))))

(defconst yeah-turn--path-regexp
  "\\(?:[A-Za-z0-9_.-]+/\\)?[A-Za-z0-9_.-]+\\.[A-Za-z0-9_]+\\b"
  "Regexp matching a file name in an answer of the model.")

(defun yeah-turn--artifact-text (turn)
  "Return, for TURN, the text that names the files this run changed.
The state of the work holds the results of the last calls; the results
of the tools of the edit and of the write name the file they landed on.
A nudge that carries the artifacts lets the model summarize its own work
in the summary of `finish' instead of guessing what it did -- the live
run of 2026-12-03 produced its artifacts and never called `finish',
because no message it read carried them back."
  (let ((paths nil))
    (dolist (entry (yeah-turn-work-state turn))
      (when (member (car entry) '("edit" "write"))
        (let ((text (cdr entry)) (start 0))
          (while (and (stringp text)
                      (string-match yeah-turn--path-regexp text start))
            (cl-pushnew (match-string 0 text) paths :test #'equal)
            (setq start (match-end 0))))))
    (if (null paths)
        ""
      (format "The run changed these files: %s.\n\n"
              (mapconcat #'identity (nreverse paths) ", ")))))

(defun yeah-turn--answer-path (answer)
  "Return the file name the model names in ANSWER, or nil.
Used to name the exact call a narration nudge should ask for."
  (and (stringp answer)
       (let ((case-fold-search nil))
         (when (string-match yeah-turn--path-regexp answer)
           (match-string 0 answer)))))

(defun yeah-turn--unused-path-tool (turn)
  "Return the first uncalled tool of TURN with a path argument, or nil.
The narration nudge names this tool
because it is the cheapest safe way to touch the project for real.
Only a tool that cannot change the world is named: the nudge of a plan
that the model has not acted on yet is advice, and advice that writes is
a write."
  (let* ((registry (yeah-turn-tools-registry turn))
         (unused (yeah-turn--unused-tools turn)))
    (seq-find
     (lambda (name)
       (let ((spec (if registry
                       (yeah-tools-with-registry registry
                         (yeah-tools-get name))
                     (yeah-tools-get name))))
         (and spec
              (cl-member (plist-get spec :kind)
                         yeah-turn--read-only-kinds :test #'equal)
              (seq-some (lambda (arg)
                          (and (listp arg)
                               (member (plist-get arg :name)
                                       '("path" "file" "directory" "pattern"))))
                        (plist-get spec :input)))))
     unused)))

(defun yeah-turn--nudge-plan-text (turn answer)
  "Return, for TURN, the nudge for a plan without a call.
ANSWER is the text the model gave instead of the call.
The nudge asks for the call and, when a tool of the run takes a path, the
exact call to make: a model that describes its next step is answered with the
step itself, and a second nudge says that the next answer must contain the
call, not a plan.

The nudge does not name the tools the run has not called yet: the request of
the harness carries them already, and a list of them is a list of every tool
of the registry -- a hundred names, most of them tools of the browser and of
the orchestrator that the run will never call, in the prompt of a run that
needs one."
  (let* ((tool (yeah-turn--unused-path-tool turn))
         (path (yeah-turn--answer-path answer))
         (repeated (> (yeah-turn-nudges turn) 1)))
    (concat
     (when repeated
       "You have already been asked to act: your next answer must contain the tool call, not a plan.\n\n")
     (format (concat "%s\n\nCall the tool you need now, with the arguments it "
                     "needs, or call `finish' with a summary when the task is "
                     "done and verified. "
                     "Do not describe what you are about to do instead of "
                     "doing it.")
             yeah-turn-nudge-message)
     (cond
      ((and tool path)
       (format (concat "\n\nMake this call now: `%s' on %s. "
                       "Your next answer must be the tool call, not a plan.")
               tool path))
      (tool
       (format (concat "\n\nMake this call now: `%s', with the `path' argument. "
                       "Your next answer must be the tool call, not a plan.")
               tool))
      (t "")))))

(defun yeah-turn--nudge-result-text (turn)
  "Return, for TURN, the nudge for a report that is not a completion.
The report comes without the `finish' call: the words of the model are
not the end of the run.  The nudge asks for the call that ends the run, or
for the work that is left, and it carries the state of the work so that the
model continues instead of starting the task over.

When the person already holds a substantive delivered answer, the nudge
asks for the exit call alone: re-demanding the report is what produced
the duplicate answers of the live run of 2026-12-29 (wave i297)."
  (let ((repeated (> (yeah-turn-nudges turn) 1))
        (delivered (yeah-turn--delivered-text-p turn)))
    (concat
     (when repeated
       "You have already been asked to finish: your next answer must be the call of `finish' or the next tool call, not another report.\n\n")
     (if delivered
         (concat "The person already holds your answer: do not write it again.\n\n"
                 "Make this call now: `finish', with a one-line summary of the "
                 "run, or `handoff' if the work is not done. Your next answer "
                 "must be the call of `finish', not another report.\n\n")
       (concat "Your answer is not a completion: this run ends through the `finish' tool.\n\n"
               (yeah-turn--work-state-text turn)
               (yeah-turn--artifact-text turn)
               (concat "If the work is done and verified, call `finish' with a summary of "
                       "what you changed and how you checked it. If it is not done, "
                       "continue with the tools you still need.\n\n")
               ;; The exact call rides with the first nudge: the live session of
               ;; 2026-12-03 evening lost a whole roundtrip between the first and
               ;; the second nudge -- the model rewrote its report once more before
               ;; the demand reached it.
               "Make this call now: `finish', with the summary argument. Your next answer must be the call of `finish', not another report.\n\n")))))

(defun yeah-turn--nudge-text (turn &optional answer context)
  "Return the nudge text for TURN after the model answered ANSWER.
CONTEXT is the road the nudge rides on: the symbol `refusal' when the
answer was empty after a refusal of the output budget, nil otherwise.
The nudge asks for the call and, when a tool of the run takes a path,
the exact call to make: a model that describes its next step is answered
with the step itself, and a second nudge says that the next answer must
contain the call, not a plan.

The nudge does not name the tools the run has not called yet: the request
of the harness carries them already, and a list of them is a list of
every tool of the registry.

A silence is not a plan: the model said nothing, and the run does not
know what it meant to do next.  The nudge of a silence carries the state
of the work instead — the tools the run called and what they returned —
and it does not name an unused tool as the next call, because a model
that is told to repeat a call starts the work over.

A silence past the warning share of the output budget is not a road to
more work: the budget of the output tokens bounds the spend of the run,
and a model that burned its output on thinking and then went silent has
neither the tokens for a new batch of work nor the attention to plan
one.  The nudge of such a silence demands the wrap-up and names the
tokens and the budget: the live run of 2026-12-14 was refused at 46,427
tokens of 49,152, answered the refusal by emptying a draft of a wave
into the chat, went silent, and was nudged back into work it could no
longer afford.

A result that reports itself in words is neither: the run is supervised,
so the words are not the end of it.  The nudge of such an answer asks
for the call of `finish' or for the work that is left."
  (cond
   ((and (yeah-turn--silent-p answer) (eq context 'refusal))
    (concat (yeah-turn--output-warning-text turn)
            "\n\nYour last answer was empty: your thinking went to the "
            "budget, and the message stayed empty.  Do not start new "
            "work: write the answer as the text of your message and "
            "call `finish' now with a short report of what you have "
            "changed and what remains undone.\n\n"))
   ((yeah-turn--silent-p answer)
    (if (yeah-turn--output-warning-p turn)
        (concat (yeah-turn--output-warning-text turn)
                "\n\nYour last answer was empty: your thinking went to the "
                "budget, and the message stayed empty.  Do not start new "
                "work: write the answer as the text of your message and "
                "call `finish' now with a short report of what you have "
                "changed and what remains undone.\n\n")
      (concat "Your last answer was empty: you have said nothing, and the task is not done.\n\n"
              (yeah-turn--work-state-text turn)
              (concat "Continue the work from there: do not repeat the calls you have "
                      "already made with the same arguments. "
                      "When the work is done, call `finish' with a summary.\n\n"))))
   ((yeah-turn--plan-p answer)
    (yeah-turn--nudge-plan-text turn answer))
   (t
    (yeah-turn--nudge-result-text turn))))

;;;; The run: ask, cancel, run

(defun yeah-turn--ask (turn prompt transport answerer)
  "Ask the model PROMPT with TRANSPORT, and continue TURN when it answers.
The ANSWERER is what answers a request for permission.

Every request of the harness starts a fresh conversation, so the model is
given the transcript of the run before the prompt: a model that is told
nothing of the work starts the task over.  The first request of a run has no
transcript and carries the prompt as it is."
  (unless (yeah-turn-done turn)
    (setf (yeah-turn-transport turn) transport
          (yeah-turn-answerer turn) answerer)
    (when (eq (yeah-turn-state turn) 'idle)
      (yeah-turn--tick turn 'user-prompt))
    ;; The ask that follows an ask closes the turn it replaces: a nudge
    ;; re-enters the model, and the turn it abandons is not running --
    ;; the journal must not read it as one.  The live session of
    ;; 2026-12-19 (session-2-e97ee3) held two such turns forever, and
    ;; the tracker of the last unclosed turn cannot even see them,
    ;; because each new turn-start overwrites the one before it.
    (when (> (yeah-turn-turns turn) 0)
      (yeah-turn--write
       turn "turn-end"
       (yeah-turn--context turn)
       :turn_id (format "%s-turn-%d" (yeah-turn-id turn)
                        (yeah-turn-turns turn))
       :state "superseded"))
    (cl-incf (yeah-turn-turns turn))
    (setf (yeah-turn-prompt turn) prompt)
    (let ((transcript (yeah-turn--transcript turn)))
      ;; The guidance of the run rides with the first prompt: the first
      ;; request has no transcript, and a model that hears the rules of
      ;; its mode before it acts does not spend the budget of the
      ;; refusals on the tools the mode forbids.
      (let ((asked (if (and (null transcript) (yeah-turn-guidance turn)
                            (stringp prompt))
                       (concat prompt "\n\n" (yeah-turn-guidance turn))
                     prompt)))
        (setf (yeah-turn-turn-event-id turn)
              (yeah-turn--write turn "user-message" (yeah-turn--context turn)
                                :payload prompt))
        (yeah-turn--write
         turn "turn-start"
         (yeah-turn--context turn)
         :turn_id (format "%s-turn-%d" (yeah-turn-id turn)
                          (max 1 (yeah-turn-turns turn)))
         :prompt prompt)
        ;; The request of the model is part of the visible run: a client
        ;; that sees no event between the prompt and the answer cannot
        ;; tell a model that thinks from a provider that never answers.
        ;; The live turns of 2026-12-05 at 10:09 and 10:15 were silent
        ;; for six minutes, and the person cancelled them because silence
        ;; was the only thing the wire said.
        (yeah-turn--write
         turn "request-started"
         (yeah-turn--context turn)
         :turn_id (format "%s-turn-%d" (yeah-turn-id turn)
                          (max 1 (yeah-turn-turns turn))))
        (setf (yeah-turn-model-fsm turn)
              (yeah-tools-with-registry (yeah-turn-tools-registry turn)
                (let ((yeah-model--override (yeah-turn-model-override turn))
                      (seconds yeah-turn-request-timeout-seconds)
                      watchdog answered)
                  ;; The watchdog is armed around the ask, before the
                  ;; transport is called: a provider that never answers
                  ;; hands the run no tick on which its deadline could be
                  ;; checked (the live session of 2026-12-19,
                  ;; session-4-322527).  Any answer -- any at all --
                  ;; cancels it: an honest slow provider is not aborted.
                  (when (and (numberp seconds) (> seconds 0))
                    (setq watchdog
                          (run-at-time
                           seconds nil
                           (lambda ()
                             (unless (or answered (yeah-turn-done turn))
                               (yeah-turn--fail
                                turn
                                (format
                                 "provider request timed out after %d seconds"
                                 seconds)))))))
                  (funcall transport
                           (if (and transcript (stringp prompt))
                               (concat transcript prompt)
                             asked)
                           (lambda (answer &optional info)
                             (setq answered t)
                             (when watchdog
                               (cancel-timer watchdog))
                             (yeah-turn--answer turn answer answerer transport info))))))))))

;;;###autoload
(defun yeah-turn-cancel (turn &optional reason)
  "Cancel TURN and its managed processes, recording an optional REASON.
Later callbacks are ignored.  The return is non-nil when an active run was
cancelled.  This does not roll back completed effects or guarantee
termination of process descendants."
  (unless (yeah-turn-done turn)
    (setf (yeah-turn-cancelled turn) t)
    (yeah-turn--write turn "cancel"
                      (yeah-turn--context
                       turn nil (yeah-turn-turn-event-id turn))
                      :payload (or reason "cancelled by user"))
    (when-let* ((pending (yeah-turn-pending-permissions turn)))
      (clrhash pending))
    ;; The cancel is a transition of the machine: a run that is not
    ;; finished can be cancelled in any state it lives in.
    (yeah-turn--tick turn 'interrupt)
    (yeah-turn--mark-done turn)
    ;; The abort is scoped to the state machine of this run: two
    ;; requests that share one buffer must not answer one cancel with
    ;; one death -- the live service of 2026-12-16 16:06:47 UTC
    ;; cancelled session-2-61c28a and the request of session-6-f3babf
    ;; answered «the model request was aborted» in the same second.
    (when-let* ((fsm (yeah-turn-model-fsm turn)))
      (let ((buffer (and (fboundp 'gptel-fsm-info)
                         (plist-get (gptel-fsm-info fsm) :buffer))))
        (cond
         ((fboundp 'yeah-gptel--abort-request)
          (funcall #'yeah-gptel--abort-request fsm buffer))
         ((and (buffer-live-p buffer) (fboundp 'gptel-abort))
          (gptel-abort buffer)))))
    (when (yeah-turn-id turn)
      (yeah-process-cancel-run (yeah-turn-id turn)))
    t))

(defvar yeah-turn--next-id 0
  "Monotonic suffix for run identifiers.")

(defun yeah-turn--fresh-id ()
  "Return a new run identifier."
  (setq yeah-turn--next-id (1+ yeah-turn--next-id))
  (format "run-%d" yeah-turn--next-id))

;;;###autoload
(defun yeah-turn-run (session prompt &optional transport answerer budget
                              max-nudges on-done steer-source input deadline
                              registry max-retries max-refusals max-calls
                              guidance max-output)
  "Run the agent loop over SESSION with PROMPT and optional context BUDGET.
TRANSPORT asks the model; when it is nil, the transport of SESSION answers.
ANSWERER answers the requests of permission the tools raise.
MAX-NUDGES bounds completion supervision.  ON-DONE is called once at a
terminal state.  STEER-SOURCE returns pending steering inputs for a batch.
INPUT is the frozen input plist captured at submission.  DEADLINE is an
optional whole-run timeout in seconds and is cancelled at terminal states.
REGISTRY is the registry snapshot of this run (from `yeah-tools-snapshot');
nil uses the shared registry.  MAX-RETRIES bounds the tries of a request that
the provider dropped.  MAX-REFUSALS bounds the calls that the permission
system refused.  MAX-CALLS bounds the calls of the tools of the run: when
the budget is spent the run asks the model for its report instead of another
call.  GUIDANCE is the text the run gives the model with its first prompt:
the rules of the mode and the tools of looking, so that the rules arrive
before the first refusal and not after the last one.  MAX-OUTPUT bounds
the output tokens the provider reports for the requests of the run: the
spend of a run can be its thinking, and when the budget is spent the run
asks the model for its report instead of another call."
  (let ((transport (or transport
                      (and (fboundp 'yeah-gptel-request) #'yeah-gptel-request)))
        (answerer (or answerer #'yeah-approval-policy-decision)))
    (unless transport
      (signal 'user-error
              (list "yeah-turn-run: no transport: gptel is not loaded and no \
transport was given")))
    (let ((turn (yeah-turn--make
                 :session session
                 :budget (or budget yeah-context-default-budget)
                 :id (or (plist-get input :id) (yeah-turn--fresh-id))
                 :max-nudges (or max-nudges yeah-turn-default-max-nudges)
                 :max-refusals (or max-refusals yeah-turn-default-max-refusals)
                 :on-done on-done
                 :steer-source steer-source
                 :original-prompt prompt
                 :input input
                 :tools-registry registry
                 :max-retries (or max-retries yeah-turn-default-max-retries)
                 :max-calls (or max-calls yeah-turn-default-max-calls)
                 :max-output (or max-output yeah-turn-default-max-output)
                 :max-session-tokens yeah-turn-default-max-session-tokens
                 :started-at (float-time)
                 :pending-permissions (make-hash-table :test 'equal)
                 :guidance guidance)))
      ;; A user-reported leak is newer evidence than the shape memory.
      ;; Clear the proof before the first ask, so the corrected answer
      ;; cannot reuse the very shortcut that produced the report.
      (when (yeah-turn--user-reports-thinking-leak-p prompt)
        (yeah-turn--forget-provider-shape turn))
      (when deadline
        (unless (and (numberp deadline) (> deadline 0))
          (signal 'user-error
                  (list "yeah-turn-run: deadline must be positive seconds")))
        (setf (yeah-turn-deadline-timer turn)
              (run-at-time deadline nil
                           (lambda ()
                             (yeah-turn-cancel turn "deadline exceeded"))))
        ;; The grace window: while there is still time to write a
        ;; handoff, the kernel demands it -- the interrupt at the
        ;; deadline is the last resort, not the plan (the owner's
        ;; decision of 2026-12-17, the chain of session-8-34c2af lost
        ;; its third turn to a silent deadline interrupt).
        (let ((grace (or yeah-turn-deadline-handoff-grace 0)))
          (when (and (> grace 0) (> deadline grace))
            (run-at-time (- deadline grace) nil
                         (lambda ()
                           (unless (yeah-turn-done turn)
                             (setf (yeah-turn-deadline-demand-given turn) t)
                             (yeah-turn--write
                              turn "nudge"
                              (yeah-turn--context
                               turn nil (yeah-turn-turn-event-id turn))
                              :payload
                              (format (concat "The deadline of this run is "
                                              "in %d seconds.  Finish what "
                                              "you can and call `handoff' "
                                              "with the exact next step "
                                              "(`next_step', 1024 characters "
                                              "at most) and the compact "
                                              "state the next run continues "
                                              "from -- the interrupt at the "
                                              "deadline will not wait for "
                                              "more work.")
                                      (round grace)))))))))
      (yeah-turn--ask turn prompt transport answerer)
      turn)))

(provide 'yeah-turn)
;;; yeah-turn.el ends here
