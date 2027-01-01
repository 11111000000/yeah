# STATUS — what works, what is open

> **Status: a ledger with a date.** Every number in this file was measured by
> the command written next to it, on the date written next to it. A number
> without a date and a command is a memory, and a memory is not evidence.
> The machine-checked truth is `spec.json`, read with `./scripts/dev map`; the
> history of the runs against a real provider is `docs/LIVE-EVIDENCE.md`.

## 1. What Yeah is

An agent harness written in Emacs Lisp. The agent runs inside Emacs rather
than beside it: the model is reached through gptel, every effect is a
permissioned Elisp function, and the history of a session is an append-only
JSONL journal. The introduction is in `README.md`, the normative design in
`docs/ARCHITECTURE.md`, and the reason for the project in `docs/VISION.md`.
In one line: the model proposes, the kernel disposes, the person owns; the
full definition, with its terms checked against primary sources, is issue 2
of the journal (`site/journal/index.html`).

## 2. What works

Each area below says what the code does on the date its measurement names,
not what it is guaranteed to do on a newer tree: a wave that lands after a
measurement can change the behaviour it measured, and a claim of this file
is a dated snapshot and not a promise. The checks that stand behind these
words are named in §4; the refresh is §5; whether a defect of an older
reading is still open is decided by `docs/STATUS.md`, the map of the
current tree and the archived ledger (`docs/archive/plan-2026-12-21.md`
§17.1, the «Repaired on…» marks), not by the reading.

### The kernel and a turn

- A run is a state machine: the states of `lib/yeah-state.el` and the
  orchestration of a turn live in `lib/yeah-turn.el`.
- A typed tool registry and the last matching permission rules. A read that
  changes nothing is answered by the harness itself and says why; the answer
  `always` becomes a rule, so the same question is not asked twice. Plan and
  Build are profiles of one engine.
- A scheduler with shared and exclusive tools, one settlement per call and
  structured failures. A failure of a handler becomes a failed tool and not
  the death of the process.
- An append-only JSONL journal with a typed event vocabulary, and the view
  models of the interface as projections of it.
- Retries with backoff, deadlines, cancellation, the queue of the person,
  steering and recovery, and the compaction of the context with pruning
  events and the recovery of a corrupt tail.  The compaction asks the model
  about the fold: every record of the journal is printed, and a long result
  is folded, so the summarizer reads the beginning and the end of it and is
  told how much of it it does not see.
- Completion supervision: a run is supervised by default, a plan is not an
  answer, and a run that spends its budget without an effect ends as failed
  rather than as done.
- The output tokens of a run are a budget of their own: 131072 by default
  (`yeah-turn-default-max-output`), counted from the tokens the provider
  reported for the settled requests of the run.  When the budget is spent
  the kernel settles the handoff itself from the checkpoint file it
  refreshed with the last words of the run (wave i338): the calls of the
  crossing batch are journaled as not executed, the run ends
  `handed-off`, and the controller continues from the checkpoint.  The
  demand road of the spent budget -- the run asks the model for its
  report instead of another call, and a model that keeps calling ends as
  a failed run that names the budget -- stands when the checkpoints are
  off (`yeah-turn-output-checkpoint-at` at 0 or 100).  The default rode
  the measured ladder of 2027-01-01 (wave i337): one task at 32768 /
  65536 / 131072 -- 32768 completed through three handoffs (20.8
  minutes, 94,479 output tokens), 65536 ended at the chain limit, 131072
  completed in one turn (16.4 minutes, 56,614 tokens) -- the winner rode
  the default, one replay per leg is the recorded caveat.  Measured
  2027-01-01:
  `./scripts/dev check tests/checks/check-the-kernel-settles-the-handoff-at-the-spent-budget.el`
  (green in 0.6 s; the control that answers the kernel predicate nil
  turns it red: the demand road completes the run and no handoff is on
  the record) and
  `./scripts/dev check tests/checks/check-a-run-that-spends-its-output-budget-asks-for-its-report.el`
  (green in 0.4 s with the checkpoints off; the control that removes the
  guard turns it red: the run does not end and the model calls the tool
  forty times).
- The silence that follows a spent-output refusal asks for the wrap-up
  (2026-12-14, wave i118): the refusal names the spend and the budget,
  the kernel remembers that the warning was spent, and a later empty
  answer is nudged to write the answer and call `finish' instead of
  being sent back to work it can no longer afford.  A silence under the
  warning share keeps the ordinary continuation nudge.  Measured
  2026-12-14:
  `./scripts/dev check tests/checks/check-an-empty-answer-names-its-budget.el`
  (green in 20.48 s; the method's control that removes the budget from
  the refusal text answers red).
- The guard tax of a live session is measured from the journal
  (2026-12-16, the Paseo session session-5-1032be): 9 nudge records
  over 65 request-started records -- 14% of the round-trips are
  demands to act or deliver, not work; 4 of the 6 delivered
  assistant-messages carry `from-thinking' -- the rescue road carried
  67% of the answers.  Commands: `journal-query type=nudge
  mode=count` and `journal-query type=assistant-message
  mode=records` over the journal of the session.  The fast path
  contract (feat/fast-path-contract) targets the tax: a correct first
  answer must cost one round-trip and zero nudges.  (superseded
  2026-12-18 by the next line's reading.)
- The guard tax after the fast path and the disciplines (2026-12-16,
  the Paseo session session-2-61c28a, kernel f35fb39): 9 nudge records
  over 167 request-started records -- 5.4% of the round-trips are
  demands, against the 14% of session-5-1032be the same morning; and
  session-6-f3babf read 4 over 151 (2.6%).  The first turn of
  session-2 still cost two nudges on a one-word answer (the texts of
  the model differed, so the repeated-word rule stood aside), and the
  live driver of 2026-12-17 measured the delivery metric of the
  reliability plan: three runs of `tests/live/live-answer-delivery.el`
  answered completed with one nudge each (2026-12-17 03:24-03:26 UTC,
  zai_3/glm-5.3-flash; the first two attempts of the evening failed on
  the stale YEAH_TEST_HOST/YEAH_TEST_MODEL environment of the shell
  that pointed the driver at api.minimax.io -- the driver answers the
  404 of the wrong host with the provider's 200-envelope error, and
  the lesson is that the driver's summary line names its host and
  model from now on).  Commands: python over the journals' fields
  type=nudge and type=request-started, 2026-12-16 16:35-16:40 UTC and
  2026-12-17 03:06-03:26 UTC.
- The live driver now carries the session prompt it measures, and the
  fast path is met against the world (2026-12-19, 04:13-04:15 UTC,
  zai_3/glm-5.3-flash, api.z.ai): the driver of
  `tests/live/live-answer-delivery.el` binds the system prompt a real
  session hears (the prelude, the name of the model and the
  disciplines, wave i160), and three runs answered completed with
  one request each -- requests=1, nudges=0, own-words=1 -- against
  the one nudge a run of the prelude-only driver paid on 2026-12-17:
  the contract of the fast path (one round-trip, zero nudges) holds
  on the live driver.  The controlled A/B of the model line alone
  (the sed that empties `yeah-disciplines-model-line`, three runs a
  side) found no difference on this metric: both sides answered
  completed with requests=1 and nudges=0 -- the line neither helps
  nor hurts the delivery of glm-5.3-flash on this question, and the
  honest number is zero lift.  Command: the driver, three runs a
  side, the logs `/tmp/opencode/live-ab-{t,c}[123].log`.
- The provider of the agent road is zai_3 on the OpenAI-compatible
  endpoint `/api/paas/v4/chat/completions` (2026-12-18, the merge
  8bee092, wave: `plugin/yeah-provider` -- `index.server.ts`,
  `shared/settings.ts`, `shared/index.server.ts`): zai_3 is the
  default provider of the plugin, glm-5.3-flash rides it.  Two live
  coordinator runs of 2026-12-18 carried real work over it
  (journals `~/.local/share/yeah/projects/2fc80a…/sessions/`):
  session-2-9b2b0e, turn 06:32:23-06:45:12 UTC, wall 769 s, 186
  provider requests, usage-summary 102 870 in / 20 587 out
  (zai_3/glm-5.3-flash) -- the activation of the two session-prompt
  claims (`3c8e969`); session-3-b37be2, turn 06:45:41-06:52:40 UTC,
  wall 419 s, 103 provider requests, usage-summary 55 591 in / 19 179
  out -- the diagnosis of the mathc copy (`c554cb1`).  Commands:
  `journal-query type=usage-summary` over both journals; the session
  stamps carry `"client":"paseo-coordinator"`.  The two session-prompt
  claims stand active in `spec.json` since `3c8e969` (2026-12-18 06:33
  UTC): `the-session-prompt-names-the-discipline-of-one-question`
  (`./scripts/dev check tests/checks/check-the-session-prompt-names-the-discipline-of-one-question.el`)
  and `the-session-prompt-names-the-self-knowledge-of-the-kernel`
  (`./scripts/dev ert tests/unit/test-yeah-acp-self-discipline.el`),
  both `holds (current)` on the map of 2026-12-18.
- A run names its own answer-shaped thinking (2026-12-18, wave i147,
  the merge 4f80be8, commit dd3b0ce on `feat/raw-thought-detection`):
  at the finish it accepts, the turn journals one `raw-thought` record
  with `:answer-in-thinking t` when the message channel stayed empty
  while the accumulated reasoning carries at least
  `yeah-turn-delivery-thinking-min-chars` -- the detection lands
  before the delivery it guards, and the record joins the journal
  vocabulary (`lib/yeah-events.el`, one required field).  The three
  unit tests were shown to bite by mutation during the wave (the
  write replaced by `(when nil ...)` reds the detection test; the
  emptiness guard replaced by `t` reds the silence and helper tests;
  `./scripts/dev ert tests/unit/test-yeah-turn-raw-thought.el`, 3/3
  green, 2026-12-18 09:00 UTC).  The four standing delivery claims
  were not touched.
- The trap on the service killer was repaired on the host
  (2026-12-18, AngaraConfig commit 6301c13 `fix(guard)`, the module
  `services/paseo-fork-storm-guard.nix`, the finding
  `KB/30_decisions/yeah-audit-kill-dead-timer-2026-12-18.md`): the
  rules loader no longer ends on `|| true` -- after the load it
  demands `auditctl -l | grep -q yeah-kill` and exits 1 loudly on
  failure; `RemainAfterExit` is gone, so the oneshot ends and the
  timer (`OnBootSec=30s`, `OnUnitActiveSec=60s`) re-arms it every
  60 s, the run is idempotent (exit 0 when `yeah-kill` is already in
  `auditctl -l`); the dead `yeah-audit-kill-timer.service` shell
  (bad-setting, no ExecStart) is removed.  Measured on the host
  after the switch, 2026-12-18 11:49-11:50 UTC: `systemctl show
  yeah-audit-kill.service -p RemainAfterExit -p Type` answers
  `Type=oneshot`, `RemainAfterExit=no`; `systemctl list-timers --all
  | grep yeah` answers a future trigger in seconds and a last
  trigger 35 s ago (before the repair the same commands answered
  `Trigger: n/a` and «15h ago»); `journalctl -u
  yeah-audit-kill.service --since "2026-12-18 11:00"` shows the
  start/finish pair repeating every minute (before the repair it
  answered `-- No entries --`); `auditctl -l` itself needs root
  (the agent's shell answers `You must be root`, rc 4), so the
  in-kernel confirmation of the rules is the service's own
  post-check plus `journalctl -k | grep yeah-kill` on the first
  catch.  The diagnosis of the morning -- the green systemctl that
  lied (`status=0/SUCCESS` with stderr in `/dev/null`), the dead
  timer (oneshot + RemainAfterExit + OnUnitActiveSec never
  re-fires), zero `yeah-kill` events since 2026-12-17 -- is
  recorded in the finding with its commands.
- The four agent runs of the afternoon over zai_3 (2026-12-18, the
  journals of `session-6-b1f9fa` 08:33-08:41, `session-8-21f79a`
  08:54-09:06, `session-9-c9f9dc` 09:01-09:08 and the runner of
  session-7-467290 on AngaraConfig, all `kernel 8bee092`): 179 usage
  records together, 298 897 tokens in, 77 301 out, 5 700 928 cached,
  321 tool calls, every turn `completed` (`journal-query type=*
  mode=summary` and python over the `usage` records of the three
  journals; session-8 carries the handoff that carried wave i147's
  commit across its micro-run boundary).
- The wave allocator joined the written road of the agent (2026-12-18
  after noon, wave i148, commits 2c5e8f9 and 87300f0 on
  `docs/status-alloc-2026-12-18`).  The fact P2-1: the allocator was
  not in the flow -- `grep -c wave-next` over the project journals
  answers 0 for `session-5-a5260c`, `session-6-b1f9fa`,
  `session-8-21f79a` and `session-9-c9f9dc` (the authors of
  waves i145..i147), and 1 for `session-2-9b2b0e` -- a quoted
  payload, not a call; waves i145 and i146 were written by hand with
  `made_by: "yeah"` and no allocator trace.  The repair:
  AGENTS.md now carries the convention in the working rules
  (before creating `waves/wave-iN.json`, call `./scripts/dev
  wave-next` and take the number it names), and the discipline
  carries a biting control,
  `./scripts/dev check tests/checks/check-wave-allocator-discipline.el`
  (0.3-0.4 s): every agent-made wave above the grandfather line
  (i147) must carry `allocated_by: "wave-next"` and an id equal to
  its file name.  Shown to bite on 2026-12-18: a hand-made
  `waves/wave-i998.json` (`made_by: "yeah"`, no `allocated_by`,
  an occupied number above the line) answers exit 1 with
  `wave-i998.json: made_by=yeah, allocated_by=nil, not wave-next`;
  the tree without the mutation answers exit 0.  Wave i148 itself
  was made through the allocator (`./scripts/dev wave-next`
  answered 148, rc 0, and the file carries
  `allocated_by: "wave-next"`); a fresh call at 11:59 UTC over the
  same tree answered 149 -- no wave-i149 exists in the tree or on
  any branch, and the difference is the allocator's own working set,
  reported here as its output, not a claimed number.
- The six findings of the fresh runs are closed (2026-12-17, the
  merge ba295a0 and the push fe2498d..f485b56): the debrief tool
  writes the file it promises, the fallback walks every untried
  backend, the cancel stops only its own request, an oversized
  handoff state is compacted by the kernel into a pointer that names
  the file it wrote, the identical handoff retry is refused with the
  road named, and the client id of the orchestrator's agent rides the
  kernel record and the service log.  The owner decisions of
  2026-12-17 landed with them: the delivery reserve of the output
  budget (the share of 20% with the floor of 4096 tokens -- the work
  of the run stands on the work line, and the tokens behind it belong
  to the delivery), the child of a delegation carries the parent's
  supervision and a supervised child that never called `finish' ends
  failed, and every session/update carries the wall clock of the
  moment it left the kernel.  The projection question is measured
  (`emacs -Q --batch -L lib -l bench/measure-projection.el` over the
  4422-record journal of session-2-61c28a, 2026-12-17 03:00 UTC):
  the median pass answers 0.170 s (best 0.161 s, warm-up 0.211 s) --
  the incremental projection is not owed by this number.
- The map of 2026-12-16: the full gate recomputed the unknown of the
  morning (the publisher claim's verdict was stale, not red; its ERT
  answers green in 2.2 s) and answered green -- 0 claims refuted, the
  only advisory is the standing claim budget of 51.  Measured
  2026-12-16: `./scripts/dev gate` (full, 2026-12-16 02:46 UTC) and
  `./scripts/dev map` (exit 0, verdict green).  (superseded
  2026-12-18: the standing protocol is the green of `./scripts/dev
  gate-fast`, exit 0, 15 s, and `./scripts/dev map`, verdict green,
  both measured 2026-12-18 07:40 UTC on `docs/status-refresh-2026-12-18`
  at 9877126 -- the map carries 53 active claims, 3 over the budget
  of 50.)  The self-development share is measured honestly now: 10 of
  111 waves since the epoch were made through the kernel
  (`./scripts/fixed-point-share`, 9.0%), and the target of the next
  release is 20%.  (superseded 2026-12-18: the share is measured
  again after the audit of the journals of 2026-12-16..18 -- 16 of
  129 waves through the kernel, 12.4%; superseded again the same
  day: the two unrecorded kernel runs of the morning are written
  down as waves i145 and i146 -- 18 of 131 waves through the
  kernel, 13.7%; superseded the same day after noon: wave i147 is
  kernel-made -- 19 of 132 waves through the kernel, 14.4%; see the
  fixed-point line of the table below and waves i144..i147.)
- A run that cannot fit its output budget hands its work off
  (2026-12-14, wave i119): the warned budget refuses every tool that
  does not end the run and names the handoff road, the `handoff' tool
  validates the four contract fields under write-time limits, the
  journal records the transfer with the frozen chain fields, and the
  run ends in the terminal state `handed-off' -- a transition, not a
  failure.  The controller queues the next micro-run by itself as an
  ordinary ask, bounded by `yeah-control-default-max-micro-runs'
  (default 4), and the queue names the chain.  Measured 2026-12-14:
  `./scripts/dev check tests/checks/check-a-run-that-cannot-fit-hands-its-work-off.el`
  and `./scripts/dev check tests/checks/check-handoff-continuation.el`
  (green in 0.68 s and 0.49 s; the discriminator controls -- zero
  warning fraction, the handoff tick replaced, a hidden event type, a
  cut continuation call, a raised chain limit -- each answer red and
  green again after the revert).  782 unit tests green
  (`./scripts/dev ert tests/unit/*.el`, 24.9 s); gate-fast and map
  answered green with the claim-budget advisory on record.
- The wait of the provider yields to the first thought: a request that
  answers within `yeah-acp-wait-marker-delay` (3 s by default) never
  says the provider was waited for, and a request that stays silent
  past the delay says it then.  Measured 2026-12-10:
  `./scripts/dev check tests/checks/check-the-wire-carries-the-road-to-the-answer.el`
  (green in 4.1 s against a real server: an instant answer carries the
  reasoning and no marker, a silent second carries the marker and then
  the reasoning; the control that makes the delay huge turns it red --
  the silent request no longer names the wait).
- The digest never reads a file whole: root sizes come from
  attributes, heads past 256 KiB are byte windows with an "at least"
  note.  Measured 2026-12-10:
  `./scripts/dev check tests/checks/check-the-digest-never-reads-a-file-whole.el`
  (green in 0.2 s; the control that lifts the window turns it red).
- The walk of a directory stops at `yeah-files-discover-max-files`
  files (20000 by default) and the glob that asked for it says so.
  Measured 2026-12-10:
  `./scripts/dev check tests/checks/check-the-walk-of-a-directory-is-bounded.el`
  (green in 0.2 s; the control that lifts the walk turns it red).
- The output reader of a job and the sentinel of a git diff answer
  with the tail of a buffer past 256 KiB
  (`yeah-process--output-tail`).  Measured 2026-12-10:
  `./scripts/dev check tests/checks/check-a-big-output-answers-with-its-tail.el`
  (green in 0.3 s; the control that lifts the tail turns it red).
- A journal query past `yeah-journal-query-max-bytes` (16 MiB by
  default) reads the tail of the journal with a note the model reads.
  Measured 2026-12-10:
  `./scripts/dev check tests/checks/check-a-journal-past-its-window-is-read-as-its-tail.el`
  (green in 0.2 s; the control that lifts the window turns it red).
- An edit or a write of a file past `yeah-edit-max-file-bytes`
  (8 MiB by default) is refused before any byte is read, with the size
  and the window in the refusal.  Measured 2026-12-10:
  `./scripts/dev check tests/checks/check-an-edit-past-its-window-is-refused.el`
  (green in 0.2 s: both refusals name the window, a file under it is
  still edited; the control that lifts the window turns it red).
- A run does not finish without words for the person: a lone `finish`
  that carries no nonempty assistant-message of the run, after a
  substantial final block of thinking (512 characters or more), is
  refused with the truth and the run continues once; a second such
  `finish` delivers that block as the message, marked as coming from
  thinking, and the finish record says so.  Measured 2026-12-11:
  `./scripts/dev check tests/checks/check-a-run-that-finishes-without-words-delivers-its-thinking.el`
  (green in 0.4 s with a fake model of the live shape; the control that
  disables the guard turns it red with the four failures of the live
  session: no refusal, one ask, no message, no mark).
- The release of a tag is one procedure: AGENTS.md and
  `docs/ENGINEERING.md` §13 name the steps (clean tree, green
  `gate-fast` and the map on the record, the bump of the one source, a
  `chore(release)` commit, the annotated tag, the push of the main and
  the tag), and `scripts/dev release VERSION "message"` does the
  mechanics -- it refuses a dirty tree and a version that does not
  advance the source, verifies the check of the one source after the
  bump, commits and tags, never pushes; `--dry-run` prints the plan.
  Measured 2026-12-11:
  `./scripts/dev check tests/checks/check-a-release-follows-one-procedure.el`
  (green in 0.7 s; the control that removes the refusal of a dirty
  tree turns it red).
- A run does not pay the provider for a repeat it already holds: a
  reading bash command that settled is remembered with the mutating
  calls of its moment, and an exact repeat with no mutation in between
  is refused with the truth (the answer is in the context; a repeat
  after a change is a new question and passes).  Measured 2026-12-11:
  `./scripts/dev check tests/checks/check-a-run-does-not-pay-for-a-repeat-it-already-holds.el`
  (green in 0.5 s with a fake bash of its own; the control that
  disables the guard turns it red with the repeat running again).
- Delivered text means substance: an assistant-message of at least
  `yeah-turn-delivery-min-text-chars` (32) characters counts as words
  for the delivery guard; a stray first token -- the live session
  session-2-b6f2e4 delivered the single character `T` over a full
  answer composed in thinking -- is not words, and the guard refuses
  the finish exactly as if nothing had been delivered.  Measured
  2026-12-11:
  `./scripts/dev check tests/checks/check-a-run-that-finishes-without-words-delivers-its-thinking.el`
  (green in 0.5 s; the degenerate scenario is part of the check).
- A stray token travels no wire: the ACP stream holds its head back
  until it holds `yeah-turn-delivery-min-text-chars` (32) characters
  and flushes it whole when the threshold is crossed; a nudged stray
  below the threshold -- the live session session-4-938e07 answered
  with the letters `Ж` and `С` -- is journaled as `stray-text` and
  carried by no wire, while a text the run accepts, however short,
  stays an assistant-message and reaches the client when the request
  settles.  Measured 2026-12-11:
  `./scripts/dev check tests/checks/check-a-stray-token-never-reaches-the-person.el`
  (green in 0.6 s; the control that zeroes the threshold turns it red
  with the letters on the wire).
- Progress notes travel their own road (wave i91): the tool `say`
  journals one short sentence about the run's progress as an
  assistant-message marked `:progress`, the wire of ACP carries it as
  part of the transcript, and the delivery guard of the finish counts
  it as exactly what it is -- a note about the work, never the answer
  of the work.  Measured 2026-12-11:
  `./scripts/dev check tests/checks/check-a-progress-note-is-not-an-answer.el`
  (green in 0.5 s; the control that removes the mark turns it red
  with the note buying the verdict).
- The finish guard refuses twice before it delivers the road: the
  second finish without words is answered with the synthesis demand --
  write the composed answer NOW as the plain text of the message, no
  finish, no tools -- and only the finish that follows the demand
  without words is accepted, with the final block of the thinking
  delivered after its head is cleaned: it starts at the last top-level
  markdown heading, or at the paragraph boundary that opens the
  Cyrillic suffix, so the English planning and the mid-word cut head
  of the live session session-4-938e07 do not travel again.  Measured
  2026-12-11:
  `./scripts/dev check tests/checks/check-a-run-that-finishes-without-words-delivers-its-thinking.el`
  (green in 0.8 s; the controls that disable the synthesis stage and
  the cleaner turn it red).
- Consecutive journal updates coalesce into one pending flush: a
  burst of records holds one render.  Measured 2026-12-10:
  `./scripts/dev check tests/checks/check-journal-updates-are-coalesced.el`
  (green in 0.2 s: five updates hold one timer and the newest view;
  the control that re-arms every update turns it red).  This is the
  excluded suspect of the freeze report, now pinned by a claim.
- Every run a controller starts carries a whole-run deadline: the
  frozen input's deadline wins, and an ask without one runs under
  `yeah-control-default-deadline-seconds` (1800 s by default).  Measured
  2026-12-10:
  `./scripts/dev check tests/checks/check-a-run-of-a-controller-ends-at-its-deadline.el`
  (green in 2.4 s: the default deadline and the frozen deadline each
  end the run with a cancel record; the control that drops the default
  turns it red).
- The scan of a directory by grep is bounded: 64 MiB of inserted
  bytes by default (`yeah-files-grep-max-scan-bytes`), paid before a
  file is opened, with a note the model reads when the search stops.
  Measured 2026-12-10:
  `./scripts/dev check tests/checks/check-the-grep-of-a-directory-is-bounded.el`
  (green in 0.2 s; the control that removes the stop turns it red).
- A read of a large file is a window: files past
  `yeah-files-read-max-bytes` (8 MiB by default) are read as their
  first bytes, cut at a whole line, with no version token and a note
  the model reads.  Measured 2026-12-10:
  `./scripts/dev check tests/checks/check-a-read-of-a-large-file-is-a-window.el`
  (green in 0.2 s; the control that removes the window turns it red).
  The live report: an interactive session froze Emacs on work logs.
- The control of the coerced dispatch bites again: the check records
  what the handler of a probe receives, and the control that drops the
  coercion makes it see the original string.  Measured 2026-12-10:
  `./scripts/dev check tests/checks/check-the-dispatch-uses-coerced-args.el`
  (green in 0.3 s; the control turns it red in 0.3 s).  The claim was
  inconclusive since the merge 2e263c8 because the old control no
  longer matched the refactored code.
- The system prompt of a session teaches the discipline of its own
  numbers: a claim about the session comes from the journal of that
  session, through `journal-query`.  Measured 2026-12-10:
  `./scripts/dev check tests/checks/check-the-session-prompt-names-the-journal-discipline.el`
  (green in 0.4 s; the control that breaks the discipline text turns
  it red).
- The budget of the output tokens warns before it refuses: at 80% of
  the budget (0.8 by default) the results of the crossing batch carry
  the warning, and the batch still runs.  Measured 2026-12-10:
  `./scripts/dev check tests/checks/check-the-budget-warns-before-it-refuses.el`
  (green in 0.3 s: both probes run, the journal holds the warning, the
  model reads it with the second result, the run finishes; the control
  that disables the warning turns it red).
- An allow of the ACP route that no question reached writes one
  `permission-auto` record, not a request-decision pair: the mode that
  allows and the workspace, shell and outside grants carry `:auto`.
  Measured 2026-12-10:
  `./scripts/dev check tests/checks/check-the-acp-allow-writes-one-record.el`
  (green in 0.4 s; the control that strips `:auto` turns it red: both
  the mode allow and the workspace grant write the pair again).
- The start of a service survives a stale socket: a service that died hard
  leaves the file of its socket on disk, the start sweeps a file nobody
  serves before it raises the server and answers nil for a name that is
  already served, and the client that meets a refused connection waits
  instead of dying with `make client process failed: Connection refused` --
  the session of 2026-12-04 could not start until the file was removed by
  hand.  Measured 2026-12-04:
  `./scripts/dev check tests/checks/check-a-stale-socket-does-not-stop-a-service.el`
  and `./scripts/dev ert tests/unit/test-yeah-service-sweep.el` (6 tests).
- The service of the editor always starts clean and reopens its own
  transcript: with `yeah-service-init-file` it starts clean and loads
  only that file, and the second `yeah-service` of one name continues
  the transcript of the name instead of multiplying journals and
  windows (wave 192).  Wave 192 also believed a service without an
  init file inherited the person's init -- the docstrings promised it
  -- but a batch Emacs never reads the person's init, whatever the
  flags say; the claim that promised inheritance was refuted by the
  experiment of 2026-12-04 (a temp HOME with a marking init.el: the
  marker never appeared, with or without `-Q`) and archived.  The
  service now always starts clean, the command carries `-Q` and
  `--batch` whatever the init file says, and a service with no model
  says so in its buffer, naming `yeah-service-init-file` as the road
  to a model.  Measured 2026-12-04:
  `./scripts/dev ert tests/unit/test-yeah-service-ui-journal.el`
  (2 tests), the control of the claim proven to bite its own test.
- The extension API of the kernel registry is documented and checked:
  the README names `yeah-service-init-file` as the extension point and
  `yeah-tools-register` as the user-facing contract, says the variable
  is set in the init of the person (a service init file cannot name
  itself) and that gptel goes on the load path the service init file
  builds itself, and a tool the init file registers runs in the
  sessions of the service -- the model
  calls it by name, the result returns to the model and the journal
  records the call with its result.  The safe-read decision now follows
  the declared risk and not the hardcoded names of the built-in reads:
  a custom tool that declares the risk `read` is not asked about,
  whatever its name, and a tool that declares no risk is asked about.
  Measured 2026-12-04:
  `./scripts/dev check tests/checks/check-a-custom-tool-of-the-init-file-runs.el`
  and `./scripts/dev ert tests/unit/test-yeah-approval.el` (16 tests);
  each claim's control proven to bite its own check.
  The async road of the profile answerer asks the same decisions (the
  no-question decision and the standing rules) before it asks the
  person, and the approval view holds every waiting question, not only
  the newest.  Measured 2026-12-23:
  `./scripts/dev ert tests/unit/test-yeah-approval.el` (18 tests) and
  `./scripts/dev ert tests/unit/test-yeah-approval-ui.el` (7 tests);
  the controls of wave i223 proven to bite their own checks.
- A budget of the refusals: a call that the permission system did not let run
  is counted, and a run that keeps calling a refused tool ends as failed with
  a record that names the tool and the reason of the refusal.
- The fields of the settlement: the `tool-end` of a call carries `exit_code`
  and `duration_ms` as fields -- the exit of a job from the metadata of its
  settlement (wave 184), the duration of a synchronous call from the call
  itself and the duration of a job from the time the job started (wave 187),
  and the note of a settled job says `exited with the code 0 in 0.2 s`.
  Measured 2026-12-03: `./scripts/dev ert tests/unit/test-yeah-turn-bash-duration.el`
  (550 tests pass, 0 unexpected); the session of the morning had 88 of 88
  records without the field, the scripted session of wave 187 carries
  `duration_ms 208` in its record.
- The guidance and the nudge: the guidance of a mode names the tools of the
  artifacts (edit and write for the files of the run) and says that a report
  in words does not end a run; the nudge that answers a report carries the
  files the run changed, and a repeated nudge names the exact call of
  `finish` -- and the exact call rides with the first nudge already, since
  the session of 2026-12-03 evening spent a whole roundtrip between the
  first and the second (wave 188).  Measured 2026-12-04:
  `./scripts/dev ert tests/unit/test-yeah-turn-guidance-artifacts.el`.
- The types of the registry: `number` is a declared type, and at the
  boundary of the check a string that names a whole or decimal number
  enters the tool as the number it names when the tool declared a number
  or an integer; a string that names no number is refused by name, and a
  declared string keeps its string.  Measured 2026-12-04:
  `./scripts/dev ert tests/unit/test-yeah-tools-string-number.el`.
- The identity of the run: the guidance of a run names its session by id
  and by the path of its journal, and `journal-query` reads the journal of
  the running session when the path is empty or not a string -- the model
  of the morning of 2026-12-04 asked for its own journal with the path
  `""`, was told no session was running, and spent a turn on a different
  session whose path a leftover file named.  Measured 2026-12-04:
  `./scripts/dev ert tests/unit/test-yeah-tools-string-number.el
  tests/unit/test-yeah-turn-guidance-artifacts.el`.
- The words of the journal and the words of an empty grep: the records
  mode of `journal-query` decodes the non-ASCII words of the journal
  before it bounds them by characters (`json-serialize` answers with the
  bytes of UTF-8, and the live session of 2026-12-04 read U+FFFD where
  its Russian words were), and a grep that answers with no matches names
  a plain pipe of the pattern, because in an Emacs regexp a plain pipe is
  a literal character and a model that wrote shell alternation read the
  empty answer as the absence of both words.  Measured 2026-12-05:
  `./scripts/dev ert tests/unit/test-yeah-journal-query.el
  tests/unit/test-yeah-files-grep-file-scope.el
  tests/unit/test-yeah-files.el`.
- The assisted finish: a supervised run whose model did the work, reported
  its result in words, and spent its nudges is completed with that report as
  its summary, and the finish record carries `assisted` -- the decision of
  the owner of 2026-12-04.  A run that never reported a result still fails.
  Measured 2026-12-04:
  `./scripts/dev ert tests/unit/test-yeah-turn-assisted.el`.
- The resume of a session: the cwd of a session travels in the header of
  its journal, and a prompt for a session the restarted service lost in its
  memory continues from that journal -- the same id answers, and the tools
  run where the session ran.  Measured 2026-12-04:
  `./scripts/dev ert tests/unit/test-yeah-acp-resume.el`.
- The times of the sessions: the modification time of a journal is an
  Emacs time value, and the fallback that resumes the latest session
  compares it with `time-equal-p' and `time-less-p' instead of `=' and
  `>', breaks a tie by the name of the file instead of `car' of a string,
  and the session list renders the time value it is given -- before the
  wave, the fallback of a service that did not start died on the pair
  `(1796466506701291292 . 1000000000)' and opened nothing.  Measured
  2026-12-07: `./scripts/dev ert tests/unit/test-yeah-product.el
  tests/unit/test-yeah-session-list.el`.
- The bound of one request of the model and the wait a client can see: a
  request that sees no answer of the provider within
  `yeah-gptel-request-timeout` seconds (240 by default, zero disables it)
  is aborted and answered with an error that names the bound, and the
  retry budget of the run treats that error like a request the provider
  dropped; the reasoning of the model re-arms the bound, so a provider
  that is still answering does not spend it.  The leg that carries the
  results of the tools back to the model is bounded the same way: a
  tool-call answer settles nothing, the bound re-arms when the kernel
  delivers a result, and the continuation writes its own
  `request-started` record -- a run a provider silenced after a tool
  call is silence the journal and the wire can see, and the live runs of
  2026-12-05 stalled eight times on that leg before the wave.  Every
  request writes a
  `request-started` record, and the ACP update of that record tells the
  client the provider is being asked -- the replay of a session skips the
  status, so the transcript a client rebuilds stays the model's.  The
  usage-summary of a run names the model its request ran on as the
  transport reported it, so a session whose model travels a route does
  not inherit the name of the service default.  Measured 2026-12-05:
  `./scripts/dev ert tests/unit/test-yeah-gptel.el
  tests/unit/test-yeah-gptel-continuation-bound.el
  tests/unit/test-yeah-turn-live-polish.el
  tests/unit/test-yeah-turn-continuation-visible.el
  tests/unit/test-yeah-acp.el`.
- The fallback of a silent provider: a run whose retry budget one
  backend spent asks the rest of its question on the model of another
  backend, the journal writes a `model-fallback` record with the from,
  the to and the reason, and the fallback holds for the rest of the run
  (the transport of the session binds the model of the run over the
  model of the session).  One fallback is the whole road the kernel
  owns: a third backend is a decision the owner did not give it, and a
  run that cannot fall back again ends failed with its reason.  Measured
  2026-12-05: `./scripts/dev ert tests/unit/test-yeah-model.el
  tests/unit/test-yeah-turn-live-polish.el tests/unit/test-yeah-acp.el`.
- The answer as it is written and the conventions of the project: a
  session passes `:stream t` to the transport and the chunks of the
  answer reach the client as `agent_message_chunk` while the model
  writes them (`yeah-acp-stream-answers`, t by default), the adapter
  keeps the chunks and answers the run once, whole, when the stream
  ends, and the record of an answer the stream carried does not repeat
  it to the client.  A session that works in a workspace reads AGENTS.md
  of the root into the system prompt of the model, bounded by
  `yeah-acp-conventions-limit` (8192 characters by default), so the
  rules of the project travel with the project.  Measured 2026-12-05:
  `./scripts/dev ert tests/unit/test-yeah-gptel.el
  tests/unit/test-yeah-acp.el`.
- The wait of the retry: a dropped request is asked again after
  `yeah-turn-retry-delays` seconds (5 before the first retry, 30 before
  every later ask and before the fallback, nil for at once), the timer
  carries the ask without spinning, and a run that ended while the timer
  waited does not ask again.  Measured 2026-12-05:
  `./scripts/dev ert tests/unit/test-yeah-turn-live-polish.el`.
- The room of the window: `yeah-context-window-budget` is a defcustom
  (48000 characters by default, doubled from 24000 on 2026-12-05), and
  the transcript and the measure of the context read the same number, as
  they always did.  The doubling is a hypothesis the benchmark measures:
  the task `recall-the-early-code` asks a model to hold a code it read
  before a long reading.  Measured 2026-12-05:
  `./scripts/dev ert tests/unit/test-yeah-context.el`.

### The tools

- The version of the kernel has one source: the VERSION file names
  it, `scripts/dev version` prints it, the `Version` header of
  `lib/yeah.el` carries it, and the newest version of README.md and of
  `site/index.html` is it -- older mentions are history.  Measured
  2026-12-11:
  `./scripts/dev check tests/checks/check-the-version-has-one-source.el`
  (green in 0.2 s; the control that breaks one place in the README
  turns it red).  The tag v0.11.0 bumped none of the four places and
  the files and the tags disagreed; the next release follows the
  source.
- Read, guarded edit and write (a version token of the file and a
  modification tick of the buffer), an asynchronous process and job tool,
  output artifacts, introspection, Elisp checks, diagnostics, a todo list and
  the git tools of the review.
- A job that outlives its call answers the session that started it:
  `job-wait` waits for the settlement of the job and is answered by it —
  the state, the exit code and the output of a run that was quiet on its
  pipe reach the model through the tool (wave i22, 2026-12-08), and no
  command of the model sleeps and no log is watched.  The quiet stretch
  is named too: the prompts of both paths and the description of `bash`
  say that a command that stays quiet may still be working, and that the
  idle bound stops a quiet command (wave i25, 2026-12-08) — the trap of
  §11.25 that the first live run of wave i24 bought with its own
  argument.
- A read of a binary file is refused before its bytes reach the result
  (a NUL byte in the first 4096 characters; the refusal names the file
  and says the tool reads text).  Measured 2026-12-10:
  `./scripts/dev check tests/checks/check-a-read-of-a-binary-file-is-refused.el`
  (green in 0.2 s; the control that removes the sniff turns it red).
  The live session of 2026-12-10 (`docs/archive/SESSION-REVIEW-2026-12-10.md`)
  lost a run to the bytes of a screenshot before this rule.
- An edit never lands on a file with unsaved changes of the person, and it
  never runs the local variables of the project.
- A todo tool of a run reaches its journal on every path of
  permission: the dispatcher binds the journal and the run around the
  batch, so a call that a rule allowed before it was asked writes its
  todo event as a call that a person answered does.  Measured
  2026-12-10:
  `./scripts/dev check tests/checks/check-a-todo-tool-of-an-allowed-run-reaches-its-journal.el`
  (green in 0.6 s with a fake model on the real turn engine; the
  control that removes the binding turns it red with the «no journal»
  refusal of the live session).  The tasks of a run are a projection of
  the journal, and a projection needs its event.
- The platform knowledge tools: `now` returns the current time in UTC and
  the local zone, `calc` evaluates exact Calc arithmetic that does not
  overflow at 64 bits, and `manual` reads an Info node of the running Emacs
  without evaluating anything.
- The skills are declarative and read-only: a session discovers
  agentskills.io-compatible folders, the model sees only a catalog of
  names and descriptions, activation reads `SKILL.md`, and references and
  assets are read as files.  A skill that is not used costs only the
  catalog entry; its instructions and resources are not loaded.  Bundled
  scripts are listed but not executed.  The optional `allowed-tools`
  field is advisory only and does not expand permissions.
- The bridge reads the live buffers of the attached Emacs and edits them:
  `bridge__buffer_edit` changes the buffer of the person, not the file
  behind it, so the person keeps the decision to save.
- Every effect carries its own verification: the result of an edit names
  every layer that ran and every layer that did not, and a layer that did
  not run says why.  The result of an edit says what landed on the disk: the
  text of the edit is compared with the file on disk, in the coding the file
  was written in, and the verification of the edit describes the file on disk
  and not the buffer of the edit.  The syntax of a file of Elisp is checked by the reader
  of Elisp (nothing of the file is evaluated), another language by the
  grammar of tree-sitter when this Emacs has one, and the diagnostics of
  the buffer are read as they are; flymake is never started.  The
  verification is a report and not a veto: the edit that landed is the edit
  the model made.
- The refactoring tools are named by the intent of the model and not by the
  technology that answers them: `rename-symbol` and `format-buffer`.  The
  backend is a strategy behind the name — the language server of the
  project when one already runs for the file, the occurrences of the word
  in the code of the scope, the indentation of the mode of the file — and
  the result names the strategy that answered and the files that changed.
  A strategy that did not answer says why, and a refusal names every
  strategy and the reason of every one of them.  The harness never starts
  a server.

### The road to the answer

- The system prompt of a session names the discipline of the question:
  one question, one call -- an answer a call of this run already gave
  is read again instead of re-asked, and calls that do not depend on
  each other travel in one block.  Measured 2026-12-11:
  `./scripts/dev check tests/checks/check-the-session-prompt-names-the-discipline-of-one-question.el`
  (green in 0.4 s; the control that breaks the opening rule turns it
  red).  The live run that paid for its absence asked fifty-three
  requests for a release that five had answered.

- The system prompt of a session names where the answer of the person
  lives: the answer is the text of the message, written in the
  language of the question; the thinking is the road to the answer and
  not the answer itself, and the summary of `finish` is a short report
  of the run, not the place for the answer.  Measured 2026-12-10:
  `./scripts/dev check tests/checks/check-the-session-prompt-names-the-answer-and-its-language.el`
  (green in 0.7 s; the control that breaks the channel phrase turns it
  red).

- The reasoning of the model reaches the client as thought chunks and
  travels whole: the wait of the provider is named first, the reasoning
  follows it, and the bound of a reasoning record is its own
  (`yeah-turn-reasoning-limit`, 8192 by default) instead of the tight
  bound of a failure reason (wave i23, 2026-12-08).  The reasoning
  arrives per round of the stream, live: the pieces are delivered as
  gptel's stream filter hands them (the correction of 2026-12-08,
  wave i29 -- the earlier record said gptel assembles the deltas into
  one block, and the source of gptel says otherwise).  The placeholder
  of the wait stays by the decision of 2026-12-05, and the pieces are
  bounded by the operator's limit (wave i23).
- The tool calls of a request reach the run even when they follow the end
  of its stream: gptel hands the end of a stream to the callback and moves
  the machine of the request to the tool state afterwards, so the call of
  the model arrives one tick later, and the transport waits that tick
  instead of settling on the silence of the end of the stream (wave i39,
  2026-12-09).  Before the wave the two attempts of the owner of the
  morning of 2026-12-09 ended with sixteen empty answers and not one tool
  call; the journals are `session-1-5081c6` and `session-2-16dc1f` of the
  data home of the service.  Measured 2026-12-09:
  `./scripts/dev check tests/checks/check-a-tool-call-after-the-stream-end-survives.el`
  (green; red on the code before the wave and red under the control of the
  claim).  The live run of the same day, 09:26-09:28 UTC, on glm-5.3-flash
  over api.z.ai (the first GLM account, its quota open again), passed
  `tests/live/live-web-fetch.el`: the call of `fetch` reached the run, the
  model read the middle of the page with offset 250, and both turns ended
  completed.

### The wire

- An ACP session/update is made text before it is made JSON: a string
  of an update that holds a raw byte becomes valid UTF-8, the update
  reaches the client, and a clean update carries its text unchanged.
  Measured 2026-12-10:
  `./scripts/dev check tests/checks/check-a-wire-update-never-kills-its-run.el`
  (green in 0.5 s; the control that removes the layer turns it red with
  the `json-value-p` that killed the live run of
  `docs/archive/SESSION-REVIEW-2026-12-10.md`).

- ACP v1 over newline JSON-RPC, on stdio and over a local socket: real
  sessions, journal updates, streamed tool calls and cancellation. Over the
  socket a cancel preempts a running prompt.
- The whole control of a session on the wire: `session/steer`,
  `session/withdraw`, `session/recover` and a `session/load` that replays the
  journal of an earlier session. The queue of the person is a projection of
  the journal events and not a second state.
- An MCP server that publishes the read-only `emacs__*` surface, and an MCP
  client that imports the tools of a foreign server under a namespaced name.
  An imported tool declares a timeout, and a call that the server never
  answers is closed by the scheduler at that bound with a failure that
  names the limit (2026-12-07, wave i10). The HTTP transport delivers a
  plain-JSON answer as well as a stream of events, reports a status that
  is not a success, and ends a dead or silent socket at its bound.

### The placements and the bridge

- Three placements — attached, service and batch — write the same events for
  the same task.
- A service Emacs that is started, connected to and stopped, and the editor
  side of it: an ACP client that connects, matches the answers to the
  requests, answers the permission requests of the service and sees the
  streamed updates.
- The emacsclient bridge to the live buffers of an attached Emacs. It is a
  capability, approved separately and off by default.

### The interface

- The walk of the screens: every interactive command of the kernel opens
  its surface, answers or refuses by `user-error`, and leaves no timer,
  process or minibuffer behind, and the walk names every interactive
  command of `lib/` -- 83 cases over 73 commands and 10 modes.  The walk
  caught three screens that did not open (the composer's `add file`
  died on a nil buffer, the shell opened into a read-only insert, the
  trash restore called `cl-find` with a broken argument), and the three
  are repaired here.  Measured 2026-12-25, inside the sandbox where a
  socket is refused: 73 passed, 0 failed, 10 service cases blocked --
  blocked is not pass, and the walk with the service block whole runs
  outside the sandbox (`emacs -Q --batch -L lib -L . -l
  tests/checks/check-every-screen-opens.el`).  The control bites: the
  sed that breaks `yeah-sidebar-toggle` answers 1 with three red
  sidebar cases.
- The journal mode: one event-derived view, updates that preserve the reading
  position, outline folding, semantic faces, and a separate multiline
  composer with a bounded history.
- The visual language of the transcript (2026-12-08, merge 0c111e8): the
  semantic icons and faces the journal renders instead of stripping, the
  clock a record writes on the message headings, the measured duration of a
  tool call on its line, the machinery of a tool call folded in the chat view
  (`TAB` shows it), the Markdown of an answer fontified in the chat view, a
  live run announced with its elapsed time in the mode line, and the
  approval question carrying its declared risk, readable arguments and
  buttons.  The ACP surface is untouched: these are Emacs projections of the
  same journal.  Measured by
  `./scripts/demo-session-screenshots.sh` (the frames of the site, 2026-12-08)
  and `./scripts/dev ert tests/unit/test-yeah-journal.el`.
- The surfaces of a session are divided (2026-12-13, wave i103): the
  header line is the identity -- brand, short title, current view, the
  hint that opens the menu -- and it fits the width it is asked to fit
  (a worst-case header that measured 202 columns now fits 80 and 40;
  the control that ignores the width turns the check red by its own
  words).  The mode line is the pulse: the live indicator with its
  elapsed time, the state, the model and the token usage in human
  units (1.7M in / 527K out).  The sidebar is the navigation: a side
  window that lists the sessions of the project with their state and
  recency, marks the session the journal reads, opens one on RET
  (`l` in a journal toggles it) and refreshes on demand, never by a
  poll.  A session's name is the first line of its first prompt, at
  most sixty columns, not the whole prompt.  Measured by
  `./scripts/dev check tests/checks/check-the-header-fits-the-window-and-keeps-the-hints.el tests/checks/check-the-mode-line-names-the-run.el tests/checks/check-the-sidebar-lists-the-sessions-of-the-project.el`
  (green in 0.8 s; each control -- the width ignored, the state frozen
  to idle, the render turned to a no-op -- answers red by its own
  assertion) and `./scripts/dev ert tests/unit/*.el` (758 tests,
  green).
- The close of a live journal is honest and the composer has a frame
  (2026-12-13, wave i104): closing the journal of a live attached run
  cancels the run and names the reason, so the journal ends with a
  cancel record and a session never reads `running` after its run is
  gone; a running session in the list or the sidebar names "the run
  may be dead" in the tooltip of its state.  The composer draws a
  display-only frame around its prompt -- an overlay, not text, riding
  on the semantic face `yeah-faces-frame`; an erased buffer takes the
  frame back.  Measured by
  `./scripts/dev check tests/checks/check-the-journal-closes-its-live-run-honestly.el tests/checks/check-the-composer-shows-its-own-frame.el`
  (green in 0.6 s; each control -- the close that cancels nothing, the
  frame call turned to a no-op -- answers red by its own assertion).
- The list keeps its word (2026-12-13, wave i105): the session list
  binds `g` to a real refresh command (the empty state promised `g
  refreshes` with g bound to nothing), the refreshed buffer rebuilds
  its columns and entries from the index, and the sidebar header
  carries a compact hint that fits its own 34-column window with the
  full reading in the tooltip.  Measured by
  `./scripts/dev check tests/checks/check-the-session-list-refreshes-on-demand.el tests/checks/check-the-sidebar-names-its-keys-within-its-width.el`
  (green in 0.44 s; each control -- the deleted g binding, the widened
  hint -- answers red by its own assertion).- The prompt knows the runtime (2026-12-13, wave i108): the system
  prompt of every session carries the self-discipline block before
  the conventions of the project -- the answer travels the message
  channel, a finish beside other tool calls is not exempt, a message
  below the stray threshold is dropped, a refusal is a command, the
  kernel is stamped in the journal, a dead service is recovered from
  its journal.  The stray threshold is read from the defcustom of
  the turn when the prompt is built.  Measured by
  `./scripts/dev ert tests/unit/test-yeah-acp-self-discipline.el`
  (2 tests, green) and `./scripts/dev check
  tests/checks/check-the-session-prompt-names-the-self-discipline.el`
  (green in 0.5 s; the control -- the insert removed -- answers red
  by its own assertion).- The ladder completes itself (2026-12-13, wave i110): a finish
  whose summary holds at least 512 characters delivers the summary
  as the message of the run, marked from-summary on the message and
  the finish record -- one ask, no refusal; a thin summary stays on
  the ladder.  Measured by `./scripts/dev ert
  tests/unit/test-yeah-turn-summary-promotion.el` (2 tests, green in
  0.5 s) and `./scripts/dev check
  tests/checks/check-a-substantial-summary-finish-delivers-the-message.el`
  (green in 1.6 s; the control -- the promotion call renamed to nil
  -- answers red by its own assertion).  Open beside it: the live
  canary of the delivery fails instantly on this host for both
  provider environments, identically on main, and deletes its
  journal before anyone reads the failure.

- The allocator of waves (2026-12-13, wave i109): `scripts/dev
  wave-next` counts the waves of the working tree and the wave stubs
  of every local branch, so the parallel agents stop re-issuing each
  other's numbers; a collision at the merge is resolved by
  renumbering.  Measured by `./scripts/dev check
  tests/checks/check-the-wave-allocator-names-the-next-free-wave.sh`
  (green in 0.4 s; the control -- the echo of a constant -- answers
  red by its own assertion).  The same commit lands the week's traps
  in ELISP_BEST_PRACTICES.md 11.31-11.35, the drain design proposal
  (docs/archive/SERVICE-STOP-VS-CLIENTS.md) and the sub-agent protocol
  (docs/SUBAGENT-PROTOCOL.md).
- The check surface follows the delivery contract (2026-12-13,
  wave i111): the plan-mode loop finishes with a substantial plan
  and the shared usage model delivers its words beside the finish as
  the streamed text of the ask.  Measured by `./scripts/dev check
  tests/checks/check-a-plan-mode-session-plans-and-finishes.el
  tests/checks/check-the-journal-holds-the-usage-of-a-request-once.el
  tests/checks/check-the-orchestrator-sees-the-usage-of-the-turn.el
  tests/checks/check-the-prompt-response-carries-the-usage-of-the-turn.el`
  (all green) and `./scripts/dev ert tests/unit/*.el` (765 tests,
  green in 22 s).  Named, not fixed: check-approval-answers-later
  fails on v0.13.0 too -- its own investigation.

- The frames of the site are of a live run again (2026-12-13): the
  demonstration on `glm-5.3-flash` -- resumed on the third GLM account
  after the first ran out of its weekly budget mid-run -- walked the
  Game of Life from the composer to the rendered page, and the demo
  script gained the sidebar frame (08) and the renumbered preview (09);
  the canary of the frames counts 01--09.  The same run caught a real
  defect: the sidebar of the product read `sessions 0` beside a finished
  session, because it looked under the project tree while the journals
  of the product live in the data home of Yeah (fixed in wave i106
  below).  Measured by
  `bash tests/checks/check-the-site-frames-show-the-current-visual.sh`
  (green: the frames of 08:3x are newer than the rendering) and the
  site suite (faces, frame, windows, help, history, links, nojs, one
  address, sharing, version, diagrams -- green).
- The sidebar of the product finds its journals (2026-12-13, wave
  i106): the sidebar resolves the durable directory of a project -- a
  root with a literal `sessions/` stays, anything else asks the product
  -- so `l` beside a product journal lists the sessions of the data
  home and marks the one the journal reads; the note of the current
  session resolves the same way.  The claim's falsifier names the
  defect and its control removes the resolution.  Measured by
  `./scripts/dev check tests/checks/check-the-sidebar-lists-the-sessions-of-the-project.el`
  (green in 0.37 s; the control answers 'the sidebar of a product
  project lists no session from the data home', exit 1).
  hint -- answers red by its own assertion).- The delivery guard judges every batch, and silence cannot end a run
  (2026-12-13, wave i107): the reading of session-2-885f36 ("Познай
  себя") found the session's own answer lost three times and proved
  each loss in the journal -- a `todo_update` beside `finish` slid
  past a guard that knew only the lone finish, a silent finish was
  accepted because the threshold of the thinking stood on the guard's
  entry, and the budget nudges taught the model to answer in the
  summary.  The guard now judges every batch that carries `finish`,
  the first refusal fires whenever the run ends without words, the
  thinking threshold gates only the synthesis ladder (which once
  delivered 133 planning characters as the answer), and the four
  budget texts name the message channel.  Measured by
  `./scripts/dev ert tests/unit/test-yeah-turn-batch-finish.el` (3
  tests, green in 0.3 s) and
  `./scripts/dev check tests/checks/check-a-finish-in-a-batch-without-a-message-is-refused.el tests/checks/check-a-finish-without-words-or-thinking-is-refused.el`
  (green in 2.2 s; each control -- the batch predicate nilled, the
  thinking threshold restored, the message phrase replaced -- answers
  red by its own assertion).

- Ask, steer, cancel, recover, withdrawal, a diff review, an Org export and
  `M-x yeah-doctor`. Icons are optional decoration; every label stays
  readable text without them.

### The delegation

- Agent presets are files. The `delegate` tool names one, and the child runs
  on the model of the preset, with the tools of the preset and the
  instructions of the preset; every tool outside the preset is refused to it.
- The child has its own session, its own permissions and its own journal, and
  the tree of the children is in the journal of the run. A restart of the
  harness finds the children of a run again.
- The journal of a run names the model of every child it started: the spawn
  of the child carries the model of the preset, the journal of the child
  carries the same model, and that model is the model the child runs on.

### The installation and the integration

- A package entry point through `package-vc` and a clean-Emacs bootstrap at
  `install/yeah-bootstrap.el`.
- The orchestrator Paseo speaks to this kernel through the plugin in
  `plugin/yeah-provider/`: the provider is registered, an agent of it runs in
  the workspace that is open in Paseo, its text reaches the timeline and its
  permissions reach the person.
- The default ACP mode is `build`, with workspace trust on by default: one
  remembered grant covers work below the session directory. Bash has a
  separate workspace-shell grant, so one answer covers later Bash commands
  there; paths outside the directory ask separately.
- The default system prompt routes live buffers, Elisp introspection,
  diagnostics and repository review to their native tools; Bash is reserved
  for external work that no purpose-built tool covers.
- Tool calls sent to Paseo carry rich titles derived from their input, and
  reasoning chunks are visible as Thinking on the ACP wire.
- Git review reads (`git_status`, `git_diff`) and `todo_list` are safe reads.
  A tool from the same batch may settle while another tool waits for the
  person; the run stays in the permission-wait state. The Paseo provider
  carries the Yeah icon.
  The ACP system prompt names the session directory and asks the model to stay
  inside it unless the person explicitly asks for another place.
- The death of a service is written and its kind is named: a service a
  signal stops mid-turn closes every live turn first -- the journal
  holds a `turn-end` of state `aborted` with a reason before the
  `service-exit` -- and the exit names the death, `killed:` for a hook
  that still has the word (a redeploy or a stop) and `clean:` for a
  serve loop that unwound on its own; the sweep of the next start
  marks a turn whose `turn-start` has no `turn-end` over a
  `service-exit` with a `turn-orphaned` record that names the
  `turn_id`.  Before the wave, every `service-exit` of the day read
  the same ("the process of the service is ending", 36 records of
  2026-12-09), the killed turn of 17:08 left four turn-starts against
  three turn-ends, and no record told the reader the turn was dead.
  Measured 2026-12-09:
  `./scripts/dev check tests/checks/check-the-service-names-its-death.el
  tests/checks/check-a-killed-service-closes-its-live-turns.el
  tests/checks/check-the-restart-marks-an-orphaned-turn.el`.
- The silence bound covers the model that stalls: the entry of
  `yeah-gptel-request-timeout-alist` matches the routed name of
  glm-5.3-flash the way it matches the name of glm-5.3, so the cheap
  model answers a bound of 360 seconds instead of being aborted at
  the default 240 while the provider still answers -- the live turns
  of 2026-12-08 14:58 and 15:55 were flash turns the default
  aborted, and both retries answered.  Measured 2026-12-09:
  `./scripts/dev check tests/checks/check-the-silence-bound-covers-flash.el`.
- The merge stop refuses a live turn, and the plugin raises a dead
  service on its own: `scripts/service-stop` reads the recent journals
  and answers 3 while a turn-start has no matching turn-end (the
  service untouched, the session and the turn named), the merge
  procedure's step 3 calls it instead of the bare pkill, and the
  plugin supervises the service it owns -- an unexpected death is
  scheduled for a re-raise (2 s, 8 s, 30 s, capped at three), a stop
  the plugin made itself never re-raises.  Measured 2026-12-09:
  `bash tests/checks/check-the-merge-stop-refuses-a-live-turn.sh`,
  `bash tests/checks/check-the-plugin-raises-a-dead-service.sh`.
- The publisher of the service's connected clients dies with the server
  (2026-12-14): the count that `scripts/service-stop` reads is written
  by a timer owned by the serve loop, not by an orphan that keeps
  ticking after the loop returns.  Measured 2026-12-14:
  `./scripts/dev ert tests/unit/test-yeah-acp-publisher.el` (green in
  2.25 s; the control that leaves the timer alive turns it red with the
  stale count 0).
- The approval journal precedes an asynchronous question (2026-12-14):
  the resolver writes `permission-request` before it calls the answerer,
  an immediate answer reuses that one record, and the second half of
  `check-approval-answers-later` follows the whole modern turn shape.
  Measured 2026-12-14:
  `./scripts/dev check tests/checks/check-approval-answers-later.el`
  (6/6 in 0.43 s; the control that removes the request write answers
  red in four async tests).
- The proof of the delivery shape belongs to one model (2026-12-14):
  the session's memory is a model-keyed list, not a session-wide
  boolean, so a fallback to another model cannot reuse the proof of the
  model that delivered from thinking.  Measured 2026-12-14:
  `./scripts/dev check tests/checks/check-a-session-remembers-its-provider-shape.el`
  (green in 0.48 s; the model-key boundary answers red by assertion).
- A reported thinking leak invalidates the shape proof (2026-12-14):
  session-2-b027d5 reused its thinking-only shortcut on the next run,
  after the user had already reported the leak with a screenshot; a
  prompt that names the leak now clears the model-keyed proof before
  the next request.  Measured 2026-12-14:
  `./scripts/dev check tests/checks/check-a-session-remembers-its-provider-shape.el`
  (green; the control that ignores the report answers red with the old
  proof still held).
- The last-resort cleaner drops planning on both sides (2026-12-14):
  session-2-b027d5 delivered a raw 16384-character block that opened
  with "e guidance says…" before **Кто я** and ended with "Let me make
  the call."; the cleaner now holds the strongest Cyrillic run, carries
  a bold or top-level heading back from a fused paragraph, and drops
  planning before and after it.  Measured 2026-12-14:
  `./scripts/dev check tests/checks/check-the-delivery-drops-the-fused-planning-head.el`
  (green in 0.29 s; disabling the new selector answers red with both
  planning roads).
- A reported thinking leak demands the message channel (2026-12-14):
  session-2-b027d5 answered the user's screenshot report from thinking
  again, so the self-discipline block now says the corrected answer
  goes into message text immediately.  Measured 2026-12-14:
  `./scripts/dev check tests/checks/check-the-session-prompt-names-the-self-discipline.el`
  (green in 0.10 s; removing the self-discipline block answers red).
- A silence after the spent-budget refusal demands wrap-up (2026-12-14):
  session-2-828a19 spent its output on thinking, met the refusal, went
  silent, and the old nudge asked it to continue work.  The refusal now
  names tokens and budget, marks that the warning was spent, and a later
  silence takes the wrap-up demand.  Measured 2026-12-14:
  `./scripts/dev check tests/checks/check-an-empty-answer-names-its-budget.el`
  (green in 20.47 s; removing the budget numbers in the control answers
  red).
- The journal folds the reasoning stream: the unseen deltas of one
  stream land in records of `yeah-turn-reasoning-fold-limit` (512)
  characters, the end of the stream and of the run flushes the tail,
  and the road survives the folds whole -- the live session of
  2026-12-09 wrote 25,618 reasoning records of 19.3 characters
  (97% of its 10 MB journal); the same road now lands as two or three
  records.  Measured 2026-12-09:
  `./scripts/dev check tests/checks/check-the-journal-folds-reasoning-deltas.el`.
- The journal reads itself: `journal-query` answers mode `runs` (one
  line per turn: boundaries, requests, tokens, terminal -- a turn the
  service killed holds "the service ended"), mode `exits` (the reasons
  of the deaths), and a window of `skip` and `limit` of the filtered
  stream, streamed line by line; an empty optional number in the tool
  registry takes the default instead of the refusal.  The live session
  of 2026-12-09 fell to 21 bash-python heredocs and one refusal of
  `last=""`; the same analysis now answers without a shell.  Measured
  2026-12-09:
  `./scripts/dev check tests/checks/check-journal-query-reads-runs-and-skips.el`.
- The truncation marker names the way forward: the model text of a
  truncated read says "continue with offset N of T total lines",
  computed from the metadata the read already carries -- the live
  session of 2026-12-09 read 27 of its 48 files blind, and
  GOALS-2026-11.md three times (offsets 1, 80, 200) before one right
  offset held it.  Measured 2026-12-09:
  `./scripts/dev check tests/checks/check-the-truncation-marker-names-the-offset.el`.
- A policy allow journals one record: the decision of the permission
  policy carries :auto, and the turn writes a single `permission-auto`
  record (action, resource, effect, scope) instead of the
  request-decision pair; a question that reached the person, and a
  deferral, keep the pair.  The live session of 2026-12-09 wrote 141
  pairs for zero refusals.  Measured 2026-12-10:
  `./scripts/dev check tests/checks/check-the-auto-permission-writes-one-record.el`.
+- The digest names paths from the project root: the labels of the
+  document heads are rendered as `docs/PLAN.md`, not `PLAN.md`, and
+  every named path resolves to a file that exists -- the live session
+  of 2026-12-09 read the project root for a docs document and was
+  refused.  Measured 2026-12-10:
+  `./scripts/dev check tests/checks/check-the-digest-names-resolvable-paths.el`.
- The share of the emergency deliveries is a measured number now
  (wave i189).  The reading of 2026-12-20 held 375 turns over the
  last 7 days and 83 of them delivered through `from-thinking`,
  `from-summary` or an assisted finish -- 22.1 percent, red above
  the gate threshold of 20 (the ten days then measured 424 turns,
  94 assisted, 22.2 percent).  The reading of 2026-12-26 measures
  the meaningful window green: the last 10 days hold 199 turns and
  37 assisted -- 18.6 percent, under the threshold; the 14-day
  window holds 400 turns, 90 assisted (22.5 percent).  The 7-day
  window carried only 31 turns this week (12 assisted, 38.7
  percent): the kernel served almost nobody in those days, and a
  window that small does not price the defect.  Measured 2026-12-26:
  `emacs -Q --batch -L lib -l yeah-delivery-health --eval "(message
  \"%S\" (yeah-delivery-health-share nil 10))"` (the 7- and 14-day
  readings ride the same command with the argument changed), and
  `./scripts/dev check tests/checks/check-delivery-health-gate.el`
  (the fixtures decide the verdict; the real data home is reported).
- The delivery-health reread of 2026-12-31 re-measured the gate on
  the journals of the morning (wave i321), the first reading after
  the armed ladder (waves i317-i320).  The gate answers green in
  every window: the last 7 days hold 144 turns and 5 assisted --
  3.5 percent; the last 10 days 163 turns, 9 assisted (5.5
  percent); the last 14 days 291 turns, 32 assisted (11.0 percent)
  -- all under the threshold of 20, against the red 22.1 percent
  of 2026-12-20.  The armed window -- the sessions started after
  07:27 UTC of that morning, ~4 sessions -- held 20 turns and 1
  emergency delivery (assisted): 5.0 percent.  The ladder bit
  live: the bash reading-streak guard fired 3 times in
  n2-answer-definition -- the first live bites of the guard that
  was blind before wave i317.  The honest caveat: the armed window
  holds only hours; the week re-measurement stays owed.
- The delivery-health reading of 2027-01-01 (the day after the armed
  ladder landed) re-measured the gate green in every window: 7 days
  hold 211 turns / 13 assisted / 6.16 percent, 10 days 219 / 13 /
  5.94, 14 days 312 / 37 / 11.86 -- all under the threshold of 20.
  Measured 2027-01-01:
  `emacs -Q --batch -L lib -l yeah-delivery-health --eval '(princ (yeah-delivery-health-verdict))'`
  and the same with `(yeah-delivery-health-share nil 10)` and `nil 14`
  (exit 0; the three shares above are its printed readings).  The
  agent-reliability gate answers green on the tree of 2027-01-01
  (3e1086b): `./scripts/dev check tests/checks/check-agent-reliability-gate.el`
  exit 0 in 377 ms ("two runs, one writer, one handoff, one stop, one
  answer each"); re-run it at the release.
  Measured 2026-12-31:
  `./scripts/dev check tests/checks/check-delivery-health-gate.el`
  (exit 0; the three shares above are its printed reading; the
  armed window and the guard bites ride the same morning's
  journals).
 
## 3. What is open
 
- The delivery health gate answers red on the live data (2026-12-20):
  22.1 percent of the turns of the last seven days were delivered
  through the emergency road, above the threshold of 20
  (`yeah-delivery-health-red-above`).  The prevention waves are in:
  i187 opens every prompt with the delivery rule, i188 learns the
  provider shape at the first wordless finish.  Watch the share over
  the coming days: the gate is the ritual that prices the defect.

- The live delegation check (`tests/live/live-two-children.el`, glm-5.3-flash
  through the zai responses endpoint) exposed the first live gap of the
  delegation (2026-12-10): the parent spawns two children and their journals
  open, but the children's turns never start -- each child journal holds only
  its header, and the parent ends with zero child ends.  The offline canary
  of wave 110 holds; the gap is in the live path of the child turn.  The
  client of the check was also fixed to match the endpoint (responses API
  needs the responses client).  Measured 2026-12-10: the live run answered
  red twice, with the children holding one record each.

The full ledger with the evidence for every item is
`docs/archive/plan-2026-12-21.md` §17.1; its distilled surface is
`docs/PLAN.md` §17.1, and the decisions that only the owner may make are
`docs/PLAN.md` §17.2. The short
list:

- **The answer and the bytes that carry it.** The live session of
  2026-12-10 (session-2-4ac805) lost a turn to a screenshot: `read`
  returned the raw bytes of a JPEG, the journal wrote the result only
  as a stand-in, and the unprotected `json-serialize` of the ACP wire
  ended the run (`json-value-p`).  The same session's auto-allowed
  todo calls were refused («this call has no journal»), and the model's
  whole answer travelled in thought chunks while the client printed
  only the finish summary — the system prompt names neither the
  language of the answer nor its channel.  The reading is
  `docs/archive/SESSION-REVIEW-2026-12-10.md`; all four repairs are measured
  (wave i65, the binary refusal of `read`; wave i66, the text layer of
  the wire; wave i67, the journal binding of a todo call on every
  permission path; wave i68, the answer and its language in the system
  prompt).  The reading of 2026-12-11
  (`docs/archive/SESSION-REVIEW-2026-12-11.md`, session-2-e8ed40) adds the next
  layer: the prompt rule cannot turn the prose of glm-5.3 out of its
  thinking channel (the content channel of that shape carries an empty
  string or one stray character), and the kernel counts a `finish`
  call as an answer, so three runs ended `completed` with zero
  delivered words and finish summaries that claimed delivery.  The
  kernel stamp and the delivery guarantee are both measured
  (waves i74 and i75).
- **The turn.** A message that reports a finished work and announces the
  next step reads as a result, and the harness does not see the plan in it.
  The verdict of a run that only talked is no longer a flat failure: since
  the decision of the owner of 2026-12-04 (wave 190) a supervised run whose
  model did the work, reported its result in words and spent its nudges is
  completed with that report as its summary, and the finish record carries
  `assisted`; a run that never reported a result still fails.  What is open
  is the price and the mixed message: the live sessions of 2026-12-04 and
  2026-12-05 (the journals `session-2-5d0da1` and `session-2-b32934`,
  measured 2026-12-05 from the records of their runs) paid a full
  roundtrip of the context for every text answer a nudge had to correct —
  three restarts in two sessions — and a message that mixes a result with
  an announced next step still reads as a result, because
  `yeah-turn-plan-regexp` matches the announcement only in its pure forms.
  The plan of the repair of the mixed message is
  `docs/archive/PLAN-USABLE-2026-11.md` §1.1, and the verdict of a research-only
  run that never changes a file is a decision of the owner.
- **The loop and the run it starts.** A session that starts a long check
  cannot see its verdict: the `bash` tool stops a command that is quiet
  on its pipe (the live session of 2026-12-08 lost three attempts of the
  method that way), the job tools see the run but nothing waits for its
  end, and the exit of the run does not return to the context of the
  model. That session escaped into a detached process and a polling loop
  whose liveness check matched its own command line — the run finished
  green in 262 s and the session never learned it
  (`docs/archive/SESSION-REVIEW-2026-12-08.md`). The repair is measured since
  2026-12-08 (wave i24): a live session ran the method, waited for its
  end with `job-wait`, read the exit code and the verdict of the run
  from the answer of the wait, and finished — the second wave made
  through the kernel. The telling is checked since wave i25 (the prompts of both paths and the description of `bash` name the quiet stretch and the idle bound). The habit is one lesson deep: the first live run
  of the same session passed an idle bound of 120 seconds and lost the
  method in its quietest check, exactly as §11.25 of
  `ELISP_BEST_PRACTICES.md` says; the second run passed no idle bound
  that could bite and walked the road whole. The claim
  `the-verdict-of-a-run-reaches-the-session` holds with a control that
  bites, and the prompts of both paths name the tool.
- **The red canary of the pipeline proof.** The canary
  `tests/checks/check-the-diagram-pipeline-renders-both-themes.sh` answers
  red on `main` since the plantuml of the user profile became the instrument
  the probe cannot strip: the missing-instrument probe sees the pipeline
  answer 0 where it must answer 3, and the textual probe names
  `scripts/demo-session-screenshots.sh`, which resolves its own Emacs since
  2026-12-07. The claim behind it is archived, so the gate does not run the
  canary; the finding, with the mechanism, is `docs/PLAN.md` §17.1
  (2026-12-08).
- **The road to the answer.** The reasoning of the model reaches the
  client as it is written since wave i191 (2026-12-19): the deltas of
  the reasoning travel as `agent_thought_chunk` while the model writes,
  and the settled records the fold flushes later carry only the suffix
  the stream did not deliver.  The excerpts travel whole since wave i23
  (the claim `the-road-to-the-answer-travels-whole`), and the wait
  placeholder stays by the decision of 2026-12-05.  The wave record is
  `waves/wave-i191.json`.
- **The provider.** Decided by the owner on 2026-12-05 (az, recorded as
  the judgment claim `the-owner-decided-a-silenced-provider-is-a-failure`):
  a run the provider silenced counts as a failure of the agent, and the
  runner of the benchmark records it against the agent.  The goal is an
  agent that recovers from a silent provider -- the bound of one request
  (2026-12-05) turns the six-minute silence into an honest error that the
  bounded retry asks again -- and not a verdict that excuses the silence.
  A provider that is overloaded and answers with an HTTP status of the
  wire is a wait of its own: the run moves into `blocked-on-rate` and the
  answer of the provider moves it back.
- **The freeze on a large read.** The live report of 2026-12-11 from
  Igor Bykov: an attached session read a half-megabyte diff and the
  interface froze for minutes (timer stopped, keyboard and mouse of
  Emacs dead).  The audit of the same day measured what the kernel
  held and what it did not: the batch benches of the day answer the
  journal render of a 500 387-byte block in 0.01 s and one pass of the
  projection over 26 425 records in 0.7 s (`emacs -Q --batch` over the
  journal of session-59, 2026-12-11); markdown-mode was absent, so the
  fontify path of the journal never ran at all.  Four repairs are
  measured (waves i86-i89: the byte window of `buffer-read`, the
  fresh-input-only approval, the display bound of a tool result, the
  skip of an unchanged refresh), each with a control that bites.  What
  stays open is in `docs/PLAN.md` §17.1: the live redisplay
  measurement (a screen is owed to it), the `main-thread-stall`
  record, the incremental projection, and the end-to-end question on
  the bench task `read-large-diff` of `parity-set-v3`.
  The «error in process sentinel: Selecting deleted buffer» the same
  session wrote into *Messages* after a command is measured and closed
  (wave i90, 2026-12-11): the git sentinel of a settled race read a
  killed buffer, the tail of a dead buffer is now an empty string, and
  the race check runs a real timeout-then-exit race green.
- A signaled error now leaves a trace the person can send: the flight
  recorder (`lib/yeah-debug.el`, wave i92) hooks `signal-hook-function'
  and captures the symbol, the redacted data and the names of the
  frames before any handler runs -- the trace is on the disk before a
  crash can eat it, bounded at twenty traces of eight kilobytes with
  repeats counted, and a bound run also journals one `error' event.
  Measured 2026-12-11: the four checks of the wave answer green in
  0.31 s (a fatal sentinel is observed while the child Emacs still
  dies with the error's own exit code), 0.25 s (the bound), 0.17 s
  (the redaction) and 0.20 s (the journal write); every control bites;
  the unit suite of the file is 5 of 5 on Emacs 30.2 and on the
  Emacs 29.4 stand; the byte-compilation is clean.
  Two probes of the same day closed the dangerous roads of the hook:
  a `signal-hook-function' that signals segfaults Emacs 30.2, and a
  caught error raised while the recorder writes still recursed signal
  and hook until the C stack died -- the recorder's guard stops both.
- A stall the interactive placement survives now names its duration:
  the refresh timer is the heartbeat (wave i93), and the fire that
  follows the thaw writes `main-thread-stall' with the milliseconds of
  silence into the journal of the session.  Measured 2026-12-11:
  `./scripts/dev check tests/checks/check-a-survived-stall-names-its-duration-in-the-journal.el`
  (green in 1.9 s; the control that zeroes the gap turns it red with
  no record; the unit suite of the file is 8 of 8).
- The heartbeat says nothing across a hidden frame (wave i199): the
  beat that sees an iconified frame forgets the baseline, the first
  beat after the return clears the suspension without a record, and a
  real block of a visible frame is named again from the new baseline --
  the phone wrote hours of stall on every return to the app, because
  the OS hides the frame before it suspends the process, and the gap
  the thaw measured was background time.  The opened agent is a whole
  screen: the switches of the phone open the session sidebar beside
  the transcript and the composer under it, and the cursor -- the
  window the keyboard follows -- waits in the input, resumed sessions
  included.  Measured 2026-12-21:
  `./scripts/dev check tests/checks/check-a-hidden-frame-names-no-stall.el`
  (green in 4.4 s; the control that makes the frame never iconified
  turns it red) and
  `./scripts/dev check tests/checks/check-the-opened-agent-shows-the-sidebar-and-the-composer.el`
  (green in 0.45 s; the seds that delete the sidebar call or nil the
  always switch turn it red); the unit suite of the file is 10 of 10.
- One session, one window, and the stall stays quiet (wave i219): the
  pick of a session that is already open focuses the journal that
  reads it -- no twin buffer, no second heartbeat -- and a
  `main-thread-stall' record renders as one dimmed bookkeeping line
  with its duration instead of a top-level event message; the icon
  decoration stays text on the Android build under `auto' (the
  fallback answers `char-displayable-p' for private-use glyphs it
  draws as empty boxes), with `always' as the verified opt-in.
  Measured 2026-12-23:
  `./scripts/dev ert tests/unit/test-yeah-product.el tests/unit/test-yeah-ui.el tests/unit/test-yeah-faces.el`
  (52 of 52 green; the three controls -- the live-buffer lookup
  disabled, the bookkeeping case deleted, the Android suppression
  removed -- each turn their file red by its own assertion).
- The model reads the flight recorder itself: the tools
  `debug_recorder' and `debug_traces' (wave i94) arm the recorder and
  return its report without a question, and the report travels as one
  string -- the same text the file of the dump carries -- so the
  bridge of the attached placement brings it back with one
  expression.  Measured 2026-12-11:
  `./scripts/dev check tests/checks/check-the-model-reads-the-flight-recorder-through-tools.el`
  (green in 0.35 s; the control that empties the traces answer turns
  it red; the unit suite of the file is 8 of 8).
- One command now hands the person the telemetry: the debrief
  (`lib/yeah-debrief.el`, wave i95) writes one report -- the version
  of Emacs and the uptime, the loaded libraries with a warning when
  a byte-compiled file is older than its source, the bridge, the
  recorder and the journals, the newest events in words, and the
  tail of *Messages*, capped and redacted -- and the file lands on
  the disk before the clipboard is asked, so a half-alive Emacs
  still leaves the report behind.  The model reads the same text
  through the tool `debrief_text' (detail `human' for the person,
  `full' for the frames).  A kernel run arms the recorder for its
  own length; the standing arm of `YEAH_DEBUG_RECORD' is the
  operator's opt-in and survives the runs; a survived stall leaves
  one line in the minibuffer that names its duration and the
  command.  Measured 2026-12-12: the six checks of the wave answer
  green in 0.36 s (the empty evening is named), 0.17 s (the bounds),
  0.30 s (the copy survives the dead clipboard), 0.30 s (a real run
  arms and disarms, and the standing arm survives it), 1.9 s (the
  real stall leaves its hint) and 0.22 s (the stale .elc is named);
  every control bites; the unit suite of the file is 11 of 11 on
  Emacs 30.2; the byte-compilation and checkdoc are clean; twelve
  fine-grained claims of stable subsystems went dormant, and the
  active budget of the map holds at 50.
- **The delegation.** A live turn of a parent with two children of a live
  provider was measured on 2026-11-23, and a child of a live provider ran
  on a model other than the model of its parent on 2026-11-24. A child that
  was running when the Emacs died is not brought back to life, and the
  budget of the supervision of a child is a decision of the owner
  (`docs/PLAN.md` §17.2).
- **The product.** A real editor against a live provider is not checked yet;
  the bridge is verified against a live Emacs server and not against a
  person's Emacs in day-to-day use; the picture of the interface is compared
  with itself and not with a stored golden picture. PTC stays experimental,
  off by default, and is not a security boundary.
- **The skills.** Declarative skills and read-only resources work; the
  scripts a skill may bundle are not executed.
- **The wire as an orchestrator sees it.** The `cwd` of a session does not
  reach the tools, the model and the permission profile cannot be changed
  over the wire, and the outcome of a run does not travel in
  `session/update`. The thinking of the model travels as it is produced
  (the journal holds the excerpts and the wire carries the stream, waves
  i23 and i29), and the state of the run travels since wave i69: the
  kernel says `yeah/thinking` when a request begins and `ended` when a
  tool is called, an answer arrives or the run settles, and the plugin of
  the orchestrator turns it into one row of the timeline that a client
  renders as «Thinking» instead of the last tool call that ended. The
  `mcpServers` of a session are imported since the
  waves 42, 43 and 66, and the live session of 2026-12-07 used them; the
  older text of this line said they are ignored, and it was wrong. The
  gaps are written down in `docs/archive/PASEO-INTEGRATION-PLAN.md`.
- **The life of the process.** A client that keeps the pipe of the server
  open leaves an Emacs process alive.  The spin was localized and repaired
  on 2026-12-01 (wave 149): the pump of the wire waited at zero seconds and
  burned a core during a served turn; it now sleeps between the turns, and
  two canaries hold the repair.  What stays open is the process left
  behind: nothing closes the pipe of the server when the session of the
  agent is over.

## 4. The evidence, and its levels

Four levels, and each level proves its own subject. A green module is not a
working product.

1. **Unit tests** of the pure transitions.
2. **Canaries** bound to the claims of `spec.json`, each with a control that
   breaks the subject and makes the check fail by an assertion.
3. **Integration checks** with real processes, real gptel contracts and a
   restart.
4. **Live checks** against a real provider. They need credentials, so no
   control can bite, and their green says nothing about the claims of the
   specification.

What was measured on 2026-12-03, on the tree that carries this file (the numbers of the unit tests and of the claims are re-measured by the waves that follow; the gate of the run of 2026-12-03 was cut short by the decision of the owner).  The standing protocol of 2026-12-18: `./scripts/dev gate-fast` -- verdict green, exit 0, ~15 s (measured 2026-12-18 07:40 UTC on `docs/status-refresh-2026-12-18` at 9877126), and `./scripts/dev map` -- verdict green, 53 active claims, 3 over the budget of 50, 252 uncovered files (advisory), 2.4 s; the map's claims that the session prompt of a session carries the discipline of one question and the self-knowledge of the kernel moved dormant -> active on `3c8e969` (2026-12-18):

| What | Measured | Command |
|---|---|---|
| The unit tests of the kernel | 624 tests, 624 results as expected, 0 unexpected, 15.2 s (2026-12-05) | `./scripts/dev ert tests/unit/*.el` |
| The skills | 13 unit tests and 1 canary pass: discovery reads only the catalog, the product and ACP system prompts carry it, activation reads `SKILL.md`, a resource is read as a file, the metadata map and allowed-tools list are parsed, and both calls are journaled (2026-12-05) | `./scripts/dev ert tests/unit/test-yeah-skill.el && ./scripts/dev check tests/checks/check-a-skill-loads-progressively-and-is-recorded.el` |
| The claims of the standing specification | 52 active claims (2026-12-08, unchanged by wave i30 — the live checks of the waves are outside the claim map): 33 are bound to a canary of `tests/checks`, 18 to a unit test, and one to the byte-compilation; the map is nine claims over the advisory budget of 40 that wave 165 named an open decision of the owner — trimming it is the owner's, not the agent's | `./scripts/dev map` |
| The reach of the controls | every control of every active claim changes at least one of the files it names (51 controls, 33 files in the copy, 2026-12-08, wave i28) | `./scripts/dev check tests/checks/check-every-control-reaches-its-subject.sh` |
| One run of the method | the runners serialize: the second run waits for the first (the check holds the lock for three seconds and the second run waits 2607 ms, 2026-12-08, wave i26) | `./scripts/dev check tests/checks/check-one-run-of-the-method-at-a-time.sh` |
| The anchors of the diagrams | every anchor of the site names the definition it points at (`file:name`, wave i27): a file that grows moves its lines, and a name that the code still defines moves nowhere — 45 anchors of 8 pictures, all resolved | `./scripts/dev check tests/checks/check-every-diagram-points-at-files-that-exist.el` |
| The require graph of the packages | the packages picture draws the 36 directed edges of require the code holds: 31 of the 36 pairs of packages joined, 5 of them in both directions, 5 absent, every package reaches every other one (wave i33, 2026-12-08) | `./scripts/dev check tests/checks/check-the-code-packages-diagram-names-every-module-of-the-kernel.el` |
| The verdict of the method | green on 2026-12-08: every one of the 47 active claims holds, and the control of every one of them was shown to bite. The evidence was bound by the run of the method that the live session `session-2-8cbebf` started detached (47 of 47 claims, wall 262 s, `docs/archive/SESSION-REVIEW-2026-12-08.md`) and read back with the map on the same tree; the map itself names the claims that exceed the advisory budget of 40 | `./scripts/dev map` |
| The transport to a live model | HTTP 200, the answer was a call of a tool; model glm-5.3-flash, host api.z.ai | `YEAH_TEST_KEY=$MINIMAX_API_KEY YEAH_TEST_HOST=api.z.ai YEAH_TEST_MODEL=glm-5.3-flash emacs -Q --batch -L lib -L . -L /home/az/.emacs.d/elpa/gptel-20261104.2111 -l tests/live/live-model-call.el` |
| A live coding task | the file was repaired (`(+ a b)`), the test of the project passes, and the run ended in the state `completed`: the model called `finish` in the third turn.  The run of 2026-11-29 ended in the state `failed` with the work done, because the model described its next step three times instead of finishing | `emacs -Q --batch -L lib -L . -L .../gptel-20261104.2111 -l tests/live/live-coding-task.el` |
| The task set of the benchmark | 27 tasks of `parity-set-v4`, each with a category of the closed list of the manifest; every check fails on an untouched workspace, every harness that could not run is recorded as `skipped: no provider`, a provider-stopped run is `blocked` rather than a failure of the agent, and the filter selects exactly what it is asked for (2026-12-25, exit 0 in 2.6 s) | `./scripts/dev bench` |
| The fixed point | the share of the waves made through Yeah: 19 of 132 waves of the epoch, 14.4% (2026-12-18, after wave i147 -- the wave of the answer-in-thinking discipline -- was made through the kernel; `sh scripts/fixed-point-share` answers «waves since i12: 132; through yeah: 19; share: 14.4%» on this tree; the earlier marks: 18 of 131 waves, 13.7% (2026-12-18, after waves i145 and i146 recorded the two unrecorded kernel runs of the morning -- session-2-9b2b0e (768 s, 202 tool calls, commit 3c8e969: the session-prompt claims activated) and session-3-b37be2 (420 s, 129 tool calls, commit c554cb1: the mathc copy environment diagnosis), both journals carry the tool calls, permissions and commits; the client of both sessions on the wire was paseo-coordinator -- the wire identifier of the client, not the author; the earlier marks: 16 of 129 waves, 12.4% (2026-12-18, after the audit of the journals of 2026-12-16..18, wave i144 -- i139 and i141 are kernel-made: the journals of session-1-50a6e0 (worktree yeah-fixedpoint, commit b6a8952) and session-1-491172 (worktree yeah-agent-t1, commit e13294c)), 13 of 116 waves, 11.2% (2026-12-17, after the live agent's own merge fc2785f), 10 of 111 waves, 9.0% (2026-12-16, after wave i126); the target of the next release is 20% -- wave i20 was the first: a live session edited `tests/live/live-model-call.el`, verified the change with its own bash and finished; wave i24 was the second -- a live session wrote the three bullets of the waves i21-i23 into the README, ran `mathc run` through bash, waited for its end with `job-wait`, read the exit code and the verdict of the run from the answer of the wait, and finished; wave i30 is the third -- the same road on the waves i24-i29: a live session brought the README to those waves, ran the method, waited with `job-wait`, read exit 0 and `verdict: green` from the answer of the wait, and finished; the journal is `~/.local/share/yeah/projects/1ff0ef41…/sessions/third-wave.jsonl`, 153 records, two turns -- the first failed in one second on the provider's balance (HTTP 402) and is kept; the journal is `~/.local/share/yeah/projects/d2b16a7a…/sessions/fixed-point-road.jsonl`, 358 records, four inputs -- the failed first live run is kept in it with the idle trap that stopped its method, and so are the two load tests of the driver that failed on the balance of the default provider) | `sh scripts/fixed-point-share` |
| The checks of the site | the site is one ten-page frame and every check of it bites: the same ten site tabs and the Buffers map on every page, the navigation without JavaScript, every window seen by the frame, Back and Forward walking the windows, honest Help labels, every internal link resolving, a social card on every page and one address per named thing, the faces equal to the measurement and the ligatures off (13 canaries, 2026-12-26, all exit 0) | `./scripts/dev check tests/checks/check-site-frame.el tests/checks/check-site-nojs.el tests/checks/check-site-windows.el tests/checks/check-site-history.el tests/checks/check-site-help.el tests/checks/check-site-links.el tests/checks/check-site-sharing.el tests/checks/check-site-one-address.el tests/checks/check-site-faces.el tests/checks/check-site-type.el tests/checks/check-the-site-shows-the-current-version.el tests/checks/check-the-site-shows-the-diagrams.el` tests/checks/check-the-front-page-offers-the-mobile-build.el |
| The record of a benchmark run | a record carries the instant the task started, the time of its check and the share of the results the model read (the share had never been measured before 2026-12-25: the reader computed it inside its loop and threw it away); the header of a run names the version of Yeah, its revision, the task set and what each harness ran on; the reader reads the journal a harness prints as it reads the journal of Yeah (2026-12-25, exit 0) | `./scripts/dev check tests/checks/check-the-benchmark-records-what-it-cost.el` |
| The export of a run | a null stays a null, the entry of the index says what the header says and what each harness did, `tasks.json` is the manifest, the export is idempotent, a journal that carries a key of the environment is refused, the journals beyond the cap are pruned, and the static picture of the runs is written into the page between its two marks (2026-12-25, exit 0) | `./scripts/dev check tests/checks/check-the-exporter-prints-what-the-runner-wrote.el` |
| The page of the benchmark | seven windows of the frame; the latest full run of Yeah is paired with the latest full run of the competitor on the same set and model — a run Yeah made alone does not hide pi — with the spread of each harness over its full runs under every bar; every chart is an SVG the script draws from `site/benchmark/data/`, every figure says what it is and carries its numbers as a table, no number of a run is typed into the page, the journal of Yeah and the journal pi prints fold into the same steps, and the booted page draws the comparison in every window (19 tests under Node 22, 2026-12-26, exit 0) | `./scripts/dev check tests/checks/check-the-benchmark-page-draws-what-the-runner-wrote.sh` |
| The first comparison on parity-set-v4 | three independent runs on glm-5.3-flash of the first Z.ai account, Yeah against `pi`: Yeah 81 of 81, `pi` 81 of 81; the median wall clock per passed task 16.0 s against 11.7 s (×1.37, under the bar of the `cost-flag`); 6 493 against 17 643 tokens per passed task; **no verdict**: the floors were declared for `parity-set-v3` and not renewed for the standing set (2026-12-25, `docs/LIVE-EVIDENCE.md`, the last section) | `YEAH_TEST_KEY=$ZAI_API_KEY YEAH_TEST_HOST=api.z.ai YEAH_TEST_MODEL=glm-5.3-flash ./scripts/dev bench --run` (three times, 14:34–15:28 UTC) |
| The check of the three placements | 11.4 s (it used to hang past the limit of 120 s: the boundary of the workspace refused the path of the scenario, and the fake model called the refused tool again) | `./scripts/dev check tests/checks/check-three-placements.el` |

One of the claims is a judgment and not a fact:
`the-owner-decided-the-order-of-the-next-waves` is the order of the waves,
and no check can establish it. It holds on the strength of the record of the
owner — the waves `wave-109.json` and `wave-112.json` name the decision, and
the trail of the method holds the review of the person (`producer: human`,
`independence: external`) — and not on the strength of a check. Unknown is
not pass, and a judgment is not a check.

The runner of CI has no evidence trail of its own, so the map answers unknown
there as well, and the workflow warns about it instead of failing the build.
The colour of the CI and the verdict of the method are two different things,
and this file names the second one.

The live checks are not part of CI and are not a part of the numbers above.
What each of them proves, how to run it and when it was last recorded is in
`docs/LIVE-EVIDENCE.md`.

The parity with other harnesses was piloted against `pi` on ten tasks with a
live provider and the same model on both sides (`glm-5.3-flash`): the
pilot of 2026-11-24 03:06 measured 10 of 10 for Yeah and 10 of 10 for `pi`,
and the pilot of 02:17 the same day measured 9 of 10 for Yeah and 10 of 10
for `pi`. The sample is small, and the numbers differ between runs with the
noise of the provider — the same agent measured nine and then ten of ten.
The thresholds of the parity are now declared (2026-12-07, the judgment
claim `the-owner-set-the-parity-threshold`, `docs/PLAN.md` §13): at least
17 of 21 and at least one task fewer than the comparator, with a repetition
to three runs when the difference is two tasks or fewer. The pilots above
ran the ten-task set of their day, not `parity-set-v1`, so nobody may quote
them as a verdict about parity.

The first comparison on `parity-set-v1` is published (2026-12-07,
`docs/LIVE-EVIDENCE.md`, the last section): three independent runs on
**glm-4.5-air of the third Z.ai account**, the same model, account and
host on both sides — Yeah passed **63 of 63** and `pi` 63 of 63, the
aggregate floor of 51 of 63 is met, and the difference is 0, so **parity
holds by the declared rule**.  Two limits travel with the number: both
sides sat at the ceiling of the set (the margin is not measured), and the
harnesses speak different dialects of one endpoint — OpenAI-compatible
for Yeah, anthropic-messages for pi — the same shape of difference as
the pilot.  The verdict is of this model and this account, not of
glm-5.3-flash; the MiniMax comparison waits for the balance of that
account.

The second comparison on `parity-set-v1` is published the same day
(2026-12-07, `docs/LIVE-EVIDENCE.md`, the last section): three
independent runs on **glm-5.3-flash of the first Z.ai account**, the
same model, account and host on both sides — Yeah passed **61 of 63**
and `pi` 63 of 63.  The aggregate floor of 51 of 63 is met, the
difference of 2 is within the tolerance of three, so **parity holds by
the declared rule** — this time with the margin measured, not at the
ceiling.  Both losses are `change-existing-behaviour` and both are the
finish coin of the cheap model: one run ended in a `finish` against the
model's own verification of a broken edit (the check's Emacs exited 255
on the broken file), one in the report-in-words shape.  The median wall
clock per passed task is 22.9 s for Yeah against 11.5 s for `pi`,
under the 2× bar of the `cost-flag`.  The dialect of the endpoint is
the same named limit as in the first comparison.  The lane of the
stands is the owner's (2026-12-07): bench runs on the cheap GLM of the
first account; the waves of the kernel are made on senior models.

The first comparison on `parity-set-v4` is published (2026-12-25,
`docs/LIVE-EVIDENCE.md`, the last section): three independent runs on
**glm-5.3-flash of the first Z.ai account**, the same account and host on
both sides — Yeah passed **81 of 81** and `pi` 81 of 81.  **No verdict is
claimed:** the floors were declared for `parity-set-v3` and were not renewed
for the twenty-seven tasks of the standing set, and the decision is the
owner's (`docs/PLAN.md` §17.2).  The costs: the median wall clock per passed
task is 16.0 s for Yeah against 11.7 s for `pi`, a ratio of 1.37, under the
2× bar of the `cost-flag`; the tokens per passed task are 6 493 against
17 643 — `pi` prints its own journal, and the runner reads it since wave
i250.  Two limits travel with the numbers: both sides sit at the ceiling of
the set, and the harnesses speak two dialects of one endpoint.

## 5. How to refresh this file

```sh
./scripts/dev byte-compile-all
./scripts/dev ert tests/unit/*.el
./scripts/dev check tests/checks/*
./scripts/dev gate
```

The gate needs Emacs on `PATH` and a `mathc` that can read the specification
of the project; a tool that cannot is a blocked measurement, not a green one.
When the numbers of this file are older than the tree, the tree is the fact
and the command above is the way to it.

## 6. The road

- `docs/PLAN.md` — the live plan: the open work (§17.1) and the decisions
  of the owner (§17.2).
- `docs/archive/plan-2026-12-21.md` §17.1 — the full ledger of the open
  work, with the «Repaired on…» marks of the closed defects.
- `docs/archive/ARCHITECTURE-CATCHUP-PLAN.md` — archived on 2026-12-21:
  the tracks landed; the verdict of the tree is `./scripts/dev map`.
- `docs/archive/PASEO-INTEGRATION-PLAN.md` — archived on 2026-12-21: the
  order of the work lives in `docs/archive/plan-history.md` §19, and the
  open wire gaps are distilled in `docs/PLAN.md` §17.1.
