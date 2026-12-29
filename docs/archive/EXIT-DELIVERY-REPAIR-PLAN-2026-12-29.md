# The exit and the delivery: a repair plan (2026-12-29)

Grounded in the code of `lib/yeah-turn.el` (version token `7e1947c3d596`)
and the journal of session-3-c0617c, turn `input-ebc54c2c…` (14:38–14:46
UTC), where one answer was delivered **three times** and the run still
ended `failed`.  This is a forward plan, not an archive: the waves below
are open work.  It folds into `docs/PLAN.md` §17.1 item 1 (the delivery
health watch) and item 15 (a handoff refused at a spent budget has no
corrective retry).

## The incident, from the journal

- Work line crossed at 26407 / 28655 output tokens (work line = 32768 −
  6554 reserve = 26214): two budget refusals of work batches.
- The model composed answer #1 as streamed text **and** a `finish` call.
  The streamed text was journaled as `assistant-message` before the batch
  was judged (`yeah-turn--take-calls`, :2732).  The `finish` was refused
  at 36671 of 32768: the delivery itself (answer + summary + the thinking
  that composed them) had pushed the settled output past the **full** cap.
- The refusal text said "write the answer as the text of your message,
  then call `finish` now" → the model wrote answer #2 as bare text.
- The answer road classed a substantive delivered answer as *premature*
  and nudged "You have already been asked to finish … not another report"
  (`yeah-turn--nudge-result-text`, :4346) → re-ask, turn-1 `superseded`
  (:4438), turn-2.
- Turn-2 emitted answer #3 and an exit that was refused again; wrap-ups
  exhausted → `yeah-turn--end-on-report` (:1893) → `unfinished` + `error`,
  turn-2 `failed`.  The person held the answer three times; the journal
  says "the model did not report".

## The four defects, in the code

1. **The output budget is the only budget that can refuse the exit.**
   `yeah-turn--output-budget-spent-p` (:1746) measures an exit batch
   against the *full* `max-output`; once settled ≥ cap, `finish`/`handoff`
   are refused.  The calls budget (:1697, :1716) and the session ceiling
   (:2093) already exempt the exit unconditionally.  The docstring of
   `yeah-turn--batch-carries-exit-p` (:2227) claims "the budgets of the
   calls and of the output do not stand in the way of an end" — the output
   predicate does not honour that past the cap.  This is the trap: the
   reserve protects the delivery from *work*, but nothing protects the
   *exit* after the delivery overshot.

2. **The refusal demand re-invites an already-delivered answer.**
   `yeah-turn--output-report-text` (:1879) always says "write the answer
   as the text of your message".  When `yeah-turn--delivered-text-p`
   (:2236) is already true, this provokes a duplicate full answer.

3. **The answer road re-demands a full delivered answer.**
   In `yeah-turn--answer-text` the `premature` clause includes
   `(and tools-used supervised-p)` (:3850–3870), so a substantive answer
   the person already holds is nudged again.  There is no clause "the
   person holds the answer; stop demanding reports".  The assisted-finish
   rescue (:3884, `yeah-turn--finish-assisted` :3709, default `t` :475)
   only fires after the nudge budget is spent *and* the run reaches that
   branch — the budget-refusal path (`end-on-report`) ends the run first.

4. **The verdict conflates "no exit call" with "no answer".**
   `end-on-report` (:1893) fails the run even when `delivered-text-p` is
   true.  The thinking-bottom rescue is explicitly blocked when text was
   delivered (`yeah-turn--thinking-bottom-p` :2613 requires
   `(not delivered-text-p)`), so a run that delivered text but never
   landed an exit has **no** rescue and ends `failed` — a false failure.

## The repair, in wave order (allocate numbers with `scripts/dev wave-next`)

### Wave A — the exit always lands (root fix; fixes the incident alone)

- **Change:** make `yeah-turn--output-budget-spent-p` return nil for a
  batch that carries `finish`/`handoff`, exactly as the calls budget and
  the session ceiling already do.  The work line keeps bounding *work*;
  the exit is the delivery itself and is never refused by the output
  budget.  Optionally truncate an over-long `finish` summary in the
  journal (do not refuse the exit).  Align the docstring of
  `batch-carries-exit-p` with the now-true contract.
- **Check / control:** a scripted run in the unit suite whose settled
  output is **above** the full cap and whose next batch carries `finish`
  ends `completed`, not refused.  The control bites: revert the exemption
  → the test reds.  Home: `tests/unit/test-yeah-turn-batch-finish.el`
  (and the output-budget unit file).
- **Why first:** with the exit accepted at 36671, the incident ends after
  answer #1 — no #2, no #3, no false failure.

### Wave B — the demand and the verdict stop fighting a delivered answer

- **Change (demand):** when `delivered-text-p` is true, the output-report
  refusal and the result nudge ask **only** for the exit call with a
  one-line summary — never "write the answer as the text of your message".
- **Change (answer road):** a substantive delivered answer from a
  supervised run is not classed as premature; the run finishes assisted
  on it (or asks once for the exit), instead of re-demanding a report.
- **Change (verdict):** `end-on-report` checks `delivered-text-p` first;
  when the person holds substantive words, end `completed` via the
  assisted finish with a journal record naming the rescue, not
  `unfinished` + `error`.  The thinking-bottom path stays for the no-text
  case.
- **Check / control:** a scripted run that delivers text, overshots, and
  whose exit is missing ends `completed` with an `assisted` finish record
  and emits **no second** `assistant-message` of the same answer.  Home:
  `tests/unit/test-yeah-turn-assisted.el`.
- **Scope note:** this is the broader 2026-12-10 class named in
  `yeah-turn-default-max-output` ("announced its final answer four times
  and never called finish").  Wave A removes the trap; Wave B removes the
  duplicate-answer / false-failure behaviour for models that never call
  the exit at all.

### Coordinate with the open ledger

- §17.1 item 15: the handoff-refused-by-the-validator-at-spent-budget
  retry is the same family; land its corrective retry beside Wave A.
- §17.1 item 1: after A+B, re-measure the assisted/failed share over the
  meaningful window; the delivery-health ritual stays.

## After the exit cluster: the open code work, in the project's order

Short map (full evidence in `docs/PLAN.md` §17.1 / §18); not re-derived
here:

- **Delegation rough edges** (item 2 / 27): the intermittent
  `file-already-exists` on the sessions directory under concurrent
  spawns, and the `void-variable` jka-compr errors in a child.  The
  child-start gap itself is repaired (wave i293, green twice).
- **The mixed message** (item 3): `yeah-turn-plan-regexp` matches only
  pure plan forms; a report that also announces the next step reads as a
  result.  Repair plan §1.1 of `docs/archive/PLAN-USABLE-2026-11.md`.
- **The ACP wire gaps** (item 4): session `cwd` to the tools,
  `session/set_mode` / `set_model`, run outcome in `session/update`,
  `tool_call` `kind`, the per-agent client id pass-through in
  `plugin/yeah-provider`, and closing the server pipe when the session
  ends.
- **The packaging wave** (item 9): package headers + the package-lint
  canary + `scripts/elint-install` to MELPA; prerequisite of the
  distribution decision (§17.2).
- **The product checks** (item 7): a real editor against a live provider;
  the golden-picture road is an owner decision (§17.2).
- **Infra debts** (items 10–14): the red diagram-pipeline canary, the
  flapping map under parallel workers (owner choice §17.2), the wave
  allocator that does not see branch names, the broken plugin socket
  check, the long-lived service memory budget.
- **The phone** (items 16–18): live in yeah-mobile / the device, not this
  tree; the T4 owner order in §18.

## What only the owner may decide (§17.2)

The verdict of a research-only run that never changes a file (item 3);
the golden-picture road (item 7); `MATHC_WORKERS=1` vs isolation of the
copies (item 11); the distribution decision after the packaging wave
(item 9).  The exit cluster above (A+B) is ordinary code work and needs
no owner decision beyond the usual wave review.
