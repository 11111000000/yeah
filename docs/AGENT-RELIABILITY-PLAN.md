# Agent Reliability Plan — 2026-12-30

**Status:** open plan, not a claim.  The evidence is the live session
`session-2-f9a4a8` (“Stop images opening in external program”), its duplicate
`session-2-c55bf7`, and the code named below.  The plan is the live order of
the work; it becomes a claim only when a wave carries it and a control bites.

**Owner:** the owner of Yeah.

**Related:** `docs/PLAN.md` §17.1 item 30 and §18 T5.

## 1. Why this plan exists

The task “Stop images opening in external program” was technically solved:
the `openwith` file-name handler was removed from the kernel read path and
from the service child (`waves/wave-i311.json`, merged as `59e53db`).
Operationally the run was not reliable:

- 14 turns, 7 handoffs, 3 finishes, 2 service kills and 1 unfinished;
- a duplicate Yeah session (`session-2-c55bf7`) ran in parallel on the same
  worktree while `session-2-f9a4a8` was still active;
- handoff validation failed after the tool had already accepted the call
  (`state > 4096`, `next_step > 1024`);
- the 32k output budget was spent before the first edit in several turns;
- the service was killed while a client was connected, and a finished turn
  later received `unfinished`;
- the model put the answer in reasoning/finish summary, the delivery guard
  refused the wordless finish, and extra turns were spent on delivery;
- no test measured the whole road, so the unit suite stayed green while the
  orchestration failed.

The plan fixes the mechanisms, not the symptoms.  A change is accepted only
if it removes a state or adds a control that fails on the old behaviour.

## 2. Verified findings

| ID | Severity | Evidence | Root cause | Fix | Acceptance |
|---|---|---|---|---|---|
| F1 | critical | `session-2-f9a4a8`: 7 handoffs; errors at 16:22:50 (`state > 4096`) and 16:24:05 (`next_step > 1024`) after successful tool calls | `yeah-handoff-tool` compacts state/next_step, but `yeah-turn--settle_handoff` writes the raw args; `yeah-events--check-handoff` validates again and fails | one canonical handoff normalizer; state file-backed; validation before tool return; event writes normalized fields | oversized handoff settles; journal carries a pointer; no `yeah-events: handoff ... exceeds` |
| F2 | critical | `session-2-c55bf7` started at 16:22 while `session-2-f9a4a8` was active on the same worktree | no task lease/idempotency; a second writer can start while the first is live | task lease keyed by worktree + task id; one active writer; attach or refuse the duplicate | two launches of one task: the second attaches or refuses; no second writer |
| F3 | high | `service-exit killed` at 15:52:13 and 16:52:32; final `unfinished` after finish | `yeah-service-stop` sends SIGTERM and SIGKILLs after 2 s; a live turn may not reach a terminal record | graceful drain: stop accepts no new input, waits for the active turn to reach a terminal record, then exits; forced stop writes `unfinished` synchronously | SIGTERM during a turn leaves a terminal record; no `unfinished` after finish |
| F4 | high | 14 turns, 7 handoffs; turns 5, 7, 9, 10 and 11 spent the budget before the first edit | one 32k output budget for research and implementation; warning arrives too late | task-class budgets; proactive checkpoint at 60–70%; separate research/execution; delivery reserve | replay of “Stop images” ≤3 turns; no budget refusal before the first edit |
| F5 | medium | invalid grep regex, stale edit versions, missing files, `eval-child` probe issues | tool arguments are validated after execution; errors are opaque | preflight validation; literal search mode; structured errors; one safe retry with fresh read | invalid regex rejected before execution; stale edit retries once with current version |
| F6 | medium | `session-4-6072d6`: 9 fallbacks in a row, ~30 s each | quota exhaustion is treated as a retryable road; every backend is tried repeatedly | circuit breaker per account; quota-exhausted is terminal until reset; no subagent spawn during quota exhaustion | 0 fallback loops; quota error names the reset time and stops |
| F7 | medium | wordless finish refused; extra turns spent on delivery | answer lives in reasoning/finish summary; UI waits for assistant-message | finish carries answer text; UI renders finish summary as answer when message is empty; no extra delivery turn | answer delivered once; no wordless-finish loop |
| F8 | medium | unit suite green; orchestration red | no end-to-end reliability gate | synthetic task + assertions: duplicate session, handoff validation, service kill, terminal state; CI report | gate red on old behaviour, green on new; metrics in `docs/STATUS.md` |

## 3. Target invariants

1. **One task, one writer.**  A task lease names the worktree, the task id,
   the owner session and the owner process.  A second writer attaches to the
   owner or is refused with the owner named; it never edits beside it.
2. **Handoff is a kernel-owned checkpoint.**  The model writes a summary and
   a next step; the kernel owns the state file and the pointer.  The event
   never carries a state the kernel did not normalize.
3. **Terminal state is monotonic.**  A `finish` or `handoff` cannot be
   overwritten by a later `unfinished` or `service-exit` of the same turn.
4. **Budget is task-class and checkpoint-aware.**  Research and
   implementation have different budgets; a checkpoint is written before the
   budget is spent, not after the refusal.
5. **Tool contracts validate before execution.**  A bad regex, a stale edit
   or a missing path is refused with a structured error before a process or a
   file is touched.
6. **Quota is circuit-broken.**  A spent account is not retried; the run
   stops or falls back once, and names the reset time.
7. **Answer delivery has one road.**  The answer is the message text; the
   finish summary is a report, not a second answer.  If no message exists,
   the UI renders the summary as the answer and marks it.
8. **Reliability is measured.**  The gate runs the whole road: two launches,
   a budget, a handoff, a service stop, a terminal record.

## 4. Workstreams

### W0 — Contracts and test harness (root)

Create the wave with `./scripts/dev wave-next` at implementation start (the
next free number at the time of writing is i313; re-ask before creating the
file).  Add the acceptance tests before the fixes:

- `tests/checks/check-handoff-normalizes-before-the-event.el`;
- `tests/checks/check-one-writer-per-task.el`;
- `tests/checks/check-service-stop-drains-a-turn.el`;
- `tests/checks/check-task-budget-checkpoints-before-refusal.el`;
- `tests/checks/check-tool-preflight.el`;
- `tests/checks/check-quota-circuit-breaker.el`;
- `tests/checks/check-answer-delivery-one-road.el`;
- `tests/checks/check-agent-reliability-gate.el`.

Each check must fail on the current tree and pass after its workstream.

### W1 — Handoff as a kernel-owned checkpoint

Files: `lib/yeah-builtins.el`, `lib/yeah-events.el`, `lib/yeah-turn.el`.

- Move the limits and the normalizer into one function used by both the
  tool and the event writer.
- Always write the full state to a kernel-owned file; the event carries the
  pointer.  The continuation prompt names the pointer and the file.
- Validate before the tool returns; never let a successful tool call be
  followed by an event validation error.
- Add tests for oversized state, oversized next step, missing paths and a
  handoff at the spent budget.  Landed (wave i338): the handoff at the
  spent budget is the kernel's own -- it refreshes the checkpoint file
  with the last words of the run and settles from it; the fixtures are
  `tests/unit/test-yeah-turn-kernel-handoff.el` and
  `tests/checks/check-the-kernel-settles-the-handoff-at-the-spent-budget.el`.

### W2 — One writer per task

Files: `lib/yeah-service-ui.el`, `lib/yeah-service.el`, `lib/yeah-acp.el`,
`plugin/yeah-provider/server/service.ts`, `plugin/yeah-provider/index.server.ts`.

- Define the task key: worktree + task id (or normalized prompt hash when no
  task id exists).
- Add a lease file under the data home: owner pid, session id, task id,
  timestamp, heartbeat.
- On a second launch, attach to the live session or refuse with the owner
  named; never start a second writer.
- Release the lease on terminal state; sweep stale leases by pid.
- Add a two-launch test with a fake service.

### W3 — Graceful service lifecycle

Files: `lib/yeah-service.el`, `lib/yeah-acp.el`, `lib/yeah-service-ui.el`.

- Stop closes the life socket and waits for the active turn to reach a
  terminal record.
- If the deadline passes, write `unfinished` and `service-exit`
  synchronously before exit; then SIGTERM, then SIGKILL only as the last
  resort.
- A client stop waits for the service to settle; it does not kill a live
  turn by default.
- Add a SIGTERM-during-turn test and a stop-after-finish test.

### W4 — Task-class budget and checkpoint

Files: `lib/yeah-turn.el`, `lib/yeah-control.el`.

- Add budget profiles: `research`, `implementation`, `delivery`.
- Checkpoint at 60–70% of the work budget: write the state file and the
  next step before the warning.  Landed (wave i323): the checkpoint of
  the output budget rides at the settle that crosses 65 percent of the
  full budget (`yeah-turn-output-checkpoint-at`), strictly before the
  refusal of the spent budget, and the delivery that follows names the
  file; the work-budget checkpoint at a share of the work line already
  rode.  The budget profiles stay open.
- Keep the delivery reserve outside the work budget.
- The default was measured before it moved (wave i337): the budget ladder of 2027-01-01 replayed one task at 32768 / 65536 / 131072 (the journals p2-w5-32k / 64k / 128k) -- 32768 completed through three handoffs, 65536 ended at the chain limit without completing, 131072 completed in one turn -- and the default rides the measured winner. The budget profiles stay open.
- Landed (wave i338): at the spent output budget the kernel refreshes the
  checkpoint (65 percent of the full budget, wave i323) with the last
  words of the run and settles the handoff from it, so a burst that
  jumps the 65-percent window -- or a budget too small to grow one --
  still hands off from a file the kernel owns.
- Add tests for a research-heavy task and an implementation-heavy task.

### W5 — Tool contract preflight

Files: `lib/yeah-files.el`, `lib/yeah-tools.el`, `lib/yeah-edit.el`,
`lib/yeah-eval-child.el`.

- Validate grep regex before execution; offer a literal mode.
- Return the current version with a stale-edit error; allow one safe retry
  with a fresh read.
- Validate paths before `write`/`edit`; name the missing parent.
- Keep `eval-child` sandboxed; do not let a probe mutate the parent.
- Add tests for each refusal and each retry.

### W6 — Quota circuit breaker

Files: `lib/yeah-turn.el`, `lib/yeah-gptel.el`, `lib/yeah-model.el`.

- Classify quota exhaustion as terminal for that account until the reset
  time.
- Do not retry a quota-exhausted account; do not spawn subagents while the
  circuit is open.
- Allow one fallback to another backend; if no backend has quota, stop with
  the reset time.
- Add a test with two accounts: the first exhausted, the second live; the
  run falls back once and continues.

### W7 — Answer delivery contract

Files: `lib/yeah-turn.el`, `lib/yeah-journal.el`, `lib/yeah-ui.el`.

- `finish` carries an `answer` field; the summary remains a report.
- If the answer is empty, the UI renders the finish summary as the answer
  and marks it `from-summary`.
- Do not spend a separate turn on delivery; the wordless-finish refusal
  names the missing answer once.
- Add tests for message + finish, summary-only and thinking-only.

### W8 — Reliability gate

Files: `tests/checks/check-agent-reliability-gate.el`,
`lib/yeah-selftest.el`, `docs/STATUS.md`.

- Run a synthetic task twice in a clean worktree.
- Assert: one writer, no handoff validation error, no service kill, a
  terminal record, and the answer delivered once.
- Report the metrics in `docs/STATUS.md` with the command and date.
- Add the gate to `gate-fast` and the release ritual.

## 5. Parallel execution

### File ownership

| Workstream | Branch | Owner | Files |
|---|---|---|---|
| A | `feat/reliability-handoff-budget` | GLM-5.4 subagent | `lib/yeah-builtins.el`, `lib/yeah-events.el`, `lib/yeah-turn.el`, `lib/yeah-gptel.el` |
| B | `feat/reliability-service-lease` | GLM-5.4 subagent | `lib/yeah-service.el`, `lib/yeah-acp.el`, `lib/yeah-service-ui.el`, `plugin/yeah-provider/**` |
| C | `feat/reliability-tools-gate` | GLM-5.4 subagent | `lib/yeah-files.el`, `lib/yeah-tools.el`, `lib/yeah-edit.el`, `lib/yeah-eval-child.el`, `tests/**` |
| D | discriminator | GLM-5.4 subagent | read-only review; no edits |

No workstream edits a file owned by another.  The root integrates and
resolves conflicts; workers never merge into `main`.

### Concurrency

The host has four slots including the root.  Run A and B in parallel; start
C when A or B finishes.  The discriminator D reviews each branch after its
worker finishes and before the root merges it.  This keeps at most three
subagents live at once.

### Merge order

1. **B — lease and lifecycle.**  It stops duplicate writers during the rest
   of the integration.
2. **A — handoff, budget, quota, delivery.**  It makes the long task reach a
   terminal state.
3. **C — tool contracts and reliability gate.**  It proves the whole road.

Each merge runs `./scripts/dev gate-fast`, `./scripts/dev map`,
byte-compilation and the affected unit/check files.  The full gate runs
before the release, not per merge.

### Discriminator protocol

The discriminator is a read-only reviewer.  For each branch it:

1. reads the acceptance criteria and the diff;
2. runs the negative control: break the fix and require the new check to go
   red;
3. runs the positive check in an isolated worktree;
4. replays the target session or the synthetic task;
5. asserts one writer, no handoff validation error, no service kill, a
   terminal record and one delivered answer;
6. answers `PASS` or `FAIL` with commands, dates and evidence; it never
   edits code.

A `FAIL` returns to the worker with the exact finding.  The root merges only
after `PASS`.

### Model policy

Implementation subagents use GLM-5.4 (`glm-5.4` in the current catalog).
The catalog has no separate `glm-5.4-flash` id today; if one is added, use it
for the workers.  The discriminator uses GLM-5.4 for the final verdict;
`glm-5.3-flash` is allowed only for a cheap mechanical smoke, never for the
verdict.  A model substitution is recorded in the wave note.

## 6. Acceptance and metrics

- Replay “Stop images” in a clean worktree: ≤3 turns, 0 duplicate sessions,
  0 handoff validation errors, 0 service kills, terminal state.
- No `yeah-events: handoff :state exceeds` or `:next_step exceeds` in the
  journal.
- A second launch of the same task attaches or refuses; it never writes.
- SIGTERM during a turn leaves a terminal record; no `unfinished` after
  `finish`.
- No budget refusal before the first edit in the replay; no handoff loop
  longer than two.
- Invalid grep regex is rejected before execution; a stale edit retries once
  with the current version.
- A quota-exhausted account is not retried; the run stops or falls back
  once and names the reset time.
- The answer is delivered once; a summary-only finish is rendered as the
  answer and marked.
- The reliability gate is red on the old behaviour and green on the new;
  its metrics land in `docs/STATUS.md` with the command and date.

## 7. Risks and mitigations

| Risk | Mitigation |
|---|---|
| Lease false positive on a legitimate parallel task | key by task id, not only worktree; explicit override; test two different tasks in one worktree |
| File-backed handoff breaks a continuation | keep the pointer short; test the existing chain; read the file in the next run |
| Budget profiles hide cost | measure tokens and turns, not only the budget class; keep the delivery reserve |
| Preflight rejects a valid regex | literal mode; clear error; one retry; property test with a corpus |
| Circuit breaker stops too early | per-account reset time; manual override; log the reset |
| Delivery change exposes thinking | only when no message exists; mark `from-summary`; never deliver planning fragments |
| Reliability gate is flaky | deterministic fake transport; no network; run twice in CI |

## 8. Rollout

1. **Phase 0:** this plan, the wave, the test harness.
2. **Phase 1:** B (lease/lifecycle), A (handoff/budget/quota/delivery), C
   (tool contracts/gate), with D reviewing each branch.
3. **Phase 2:** integrate in the order B → A → C; run the targeted checks.
4. **Phase 3:** replay the target session, record the metrics, run the full
   gate before the release.

## 9. Definition of done

- All eight findings have code, a test and a negative control.
- The replay passes the acceptance metrics.
- No duplicate session, no handoff validation error, no service kill.
- The reliability gate is green and its metrics are in `docs/STATUS.md`.
- `docs/PLAN.md` §17.1 item 30 and §18 T5 point to this plan and are
  reconciled with the result.

## 10. Commands and evidence

- `journal-query` over `session-2-f9a4a8`: 14 turns, 7 handoffs, 3 finishes,
  2 service exits, 1 unfinished.
- `session-2-c55bf7`: duplicate at 16:22, one turn, no code.
- `rg -n "yeah-handoff-tool|yeah-turn--settle-handoff|yeah-events--check-handoff" lib/`
  — the double validation.
- `rg -n "yeah-service-stop" lib/yeah-service.el` — the 2 s SIGTERM/SIGKILL.
- `rg -n "yeah-turn-default-max-output" lib/yeah-turn.el` — the 32k budget.
- `rg -n "yeah-turn--quota-failure-p|yeah-turn--fall-back" lib/yeah-turn.el`
  — the quota road.
- `rg -n "yeah-turn--batch-carries-finish-p|yeah-turn--delivered-text-p" lib/yeah-turn.el`
  — the delivery guard.
- `rg -n "check-handoff|service-lifecycle|quota-exhausted" tests/` — the
  existing coverage and its gaps.

## 11. Amendment — 2026-12-31

The reading `docs/archive/DELIVERY-EFFICIENCY-READING-2026-12-31.md`
found that the kernel's readers of a call's arguments parse a positional
list while gptel hands a plist. Three consequences for this plan, before
any of its workstreams merges:

- **W7 and W5 are verified on the wire's form or not at all.** Their
  checks must carry the fixture as gptel delivers it
  (`(list :summary summary)`) beside the positional one. Today the checks
  of the delivery ladder are green on the positional form and red on the
  wire's. N1 of `docs/AGENT-EFFICIENCY-PLAN.md` — one conversion at the
  entry of the turn — is the prerequisite of W7 and of the assertion of
  W8, «the answer delivered once».
- **Invariant 7 needs one more clause.** «If no message exists» counts a
  remark written before a tool call as a message. N2 of that plan
  refines the rule: the summary is the answer when it is longer than the
  longest message of the run.
- **W5 and the stale retry.** `write` returns no version of the file it
  wrote, so the second overwrite by the same author is always stale.
  N3 returns it, and the retry of W5 is not needed for that case.

The order of §5 stands (B → A → C). N1 rides before A.
