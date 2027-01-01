# Agent Efficiency and Delivery Plan — 2026-12-31

**Status:** open plan, not a claim. The evidence is the reading
`docs/archive/DELIVERY-EFFICIENCY-READING-2026-12-31.md` (the session
`session-2-63b4a3`, the tree `354ec9c`, the live journals of the host and
three scanned harnesses). The near-term work is ready: its evidence is
complete and its control is red on today's tree. The long-range work is
marked **analysis** or **decision**: it is named here so that it is not
lost, and none of it is designed yet.

**Owner:** the owner of Yeah.

**Related:** `docs/PLAN.md` §17.1 items 31–32 and §18 T5;
`docs/AGENT-RELIABILITY-PLAN.md` (W5, W7, W8 — this plan refines them and
adds their prerequisite); `docs/archive/DELIVERY-EFFICIENCY-READING-2026-12-31.md`.

## 1. Why this plan exists

The session `session-2-63b4a3` lost the answer of its first turn. The
reading found two independent reasons, and neither is a matter of the
model:

- the readers of a call's arguments parse a positional list, and the
  transport hands a plist. On the wire the promotion of a summary has
  never fired (0 `from-summary` records in 1,881 journals; 49 finishes of
  512+ characters since wave i110, none promoted), and since 2026-12-30
  the refusal of a wordless finish has no road either — this last read
  from the code and shown by the checks, not yet seen on the wire;
- any message of 32 characters counts as the delivered answer, and the
  text a model writes before it calls a tool is such a message.

The same session spent 50 of the 138 calls of its third turn reading
its own journal, 36 of them through the shell, because `journal-query`
answers a malformed question with a successful empty and prints about
250 characters of identifiers on every line.

The reliability plan (`docs/AGENT-RELIABILITY-PLAN.md`) already owns the
delivery contract (W7) and the tool contracts (W5). This plan does not
repeat them. It adds what they assume and do not have: a kernel that
reads the arguments the wire sends.

## 2. The rule of the plan

A change is accepted here only if it removes a copy, a threshold or a
gate, or makes an existing one see the wire as it is. No new clause in
the ladder of delivery, no new `defcustom`, no new record flag. The
question behind every item is one of two: «what did the person receive
from this run?», asked once; and «what is in this call?», converted once.

## 3. Near-term work (ready)

### N1 — One entry for the arguments

The prerequisite of N2, and of W7 and W8 of the reliability plan.

**What.** In `yeah-turn--take-calls` (`lib/yeah-turn.el:2963`) convert the
arguments of every call once — plist, positional list or string — to the
positional list the registry declares (`yeah-tools-normalize-args`), and
hand that form to every reader. Delete the three late conversions
(`:1394`, `:1777`, `:2172`) and the private string parse of
`yeah-turn--bash-command` (`:1567–1570`). The readers do not change:
`yeah-turn--bash-command`, `yeah-turn--summary-of-batch`,
`yeah-turn--finish-answer-of-batch`, `yeah-turn--call-key`.

**Removes** three conversions and one parse; **adds** one.

**Controls** (each on a copy of the repaired tree with the repair reverted):

1. the two checks of §4.1 of the reading, with the fixture in the form
   gptel delivers: exit 1 today, exit 0 after;
2. the probe: `(:summary "R" :answer "A")` gives the summary `R` to
   `summary-of-batch` and the answer `A` to `finish-answer-of-batch`;
3. `yeah-turn--reading-bash-batch-p` answers `t` for a named bash call.

**The checks learn the wire.** The unit files and the checks of the
delivery guard and of the two bash guards get their fixture in both
forms through one helper, so the two rows sit a line apart. The texts of
the claims do not change; their evidence stops resting on a form the
transport never sends.

**What changes on the wire.** The refusal of a wordless finish, the
thinking delivery that waits for it, the promotion of a summary and the
two bash guards begin to act. The delivery health reading of
`docs/STATUS.md` the day before and the day after N1 lands is the
measurement; the open decision of §17.2 on the refusal block of wave
i108 gets its material there.

**Files.** `lib/yeah-turn.el`;
`tests/unit/test-yeah-turn-bash-read-streak.el`,
`tests/unit/test-yeah-turn-summary-promotion.el`,
`tests/unit/test-yeah-turn-batch-finish.el`; the checks of the ladder.
**Risk:** medium — guards that never fired on the wire will.

**Delivered** 2026-12-31 by wave i317: the one entry
(`yeah-turn--normalize-call-args`, one `mapcar` in
`yeah-turn--take-calls`), the three late conversions (`:1394`,
`:1777`, `:2172`) and the private string parse of
`yeah-turn--bash-command` deleted, the readers unchanged. The fixture
of the two delivery checks and of the three unit files arrives in both
shapes through one helper, the rows a line apart; the controls bite —
with the entry conversion (resp. the promotion call) sed-reverted,
both checks answer exit 1 — and 12/12 ert, `./scripts/dev parens`,
`./scripts/dev byte-compile-all` and both checks answer 0 on the
repaired tree (worktree `feat/n1-args-entry`). The day-after
delivery-health reading of `docs/STATUS.md` is still owed on the wire.

### N2 — One definition of the answer

**What.**

- One function over the records of the run answers «what did the person
  receive from this run». `yeah-turn--delivered-text-p` and
  `yeah-turn--last-delivered-text` read it; the wire's
  `yeah-acp--delivered-words-p` is deleted, and the wire asks the same
  function with the records of the run — which is what its docstring
  already promises (`lib/yeah-acp.el:1358–1372`).
- The promotion (`yeah-turn--maybe-promote-summary`, `:2941–2961`): a run
  without a message of 32 characters keeps today's rule (512); a run with
  such a message promotes the summary when the summary is longer than the
  longest of them. One arm in one condition; `:from-summary` already
  exists.
- One sentence in the description of `finish` says what becomes of a
  summary that is longer than the message (`lib/yeah-builtins.el:66–67`).

**Removes** two scans; **adds** one function and one arm.

**Controls.** A fixture of turn 1 of the session (messages of 82 and 109
characters, a summary of 261) ends with an `assistant-message` marked
`from-summary`; with the arm removed, red. A message of 1,500 characters
beside a summary of 200 sends no second answer — the case of
`a-finish-beside-delivered-words-is-not-a-second-answer`. On the wire, a
session whose first turn holds words and whose second ends on a summary
alone sends the summary; red with the scan of the whole session.

**Decisions of the owner.** The texts of two claims in `spec.json`
(protected path, `owner-reviewed`):
`a-substantial-summary-finish-delivers-the-message` and
`a-finish-beside-delivered-words-is-not-a-second-answer`.

**Files.** `lib/yeah-turn.el`, `lib/yeah-acp.el`, `lib/yeah-builtins.el`,
`spec.json`, `tests/unit/test-yeah-acp.el`, the checks of the ladder.
**Risk:** medium — 39 claims of `spec.json` name the delivery (a keyword
count over their text).

**Delivered** 2026-12-31 by wave i319: the one function
(`yeah-turn--delivered-words-of-run records run-id`) returns the
payloads of the run's own `assistant-message` records, the two readers
of the kernel sit on it, the wire's `yeah-acp--delivered-words-p` is
deleted and the finish clause of `yeah-acp--update-for` asks the same
function with the run id of the finish record — the later turn's
summary is no longer hidden behind an earlier turn's answer; the
promotion carries the second arm (a run with delivered words promotes
a summary longer than the longest of them); one sentence in the
description of `finish` says it. The controls bite: with the arm
sed-removed the new check answers exit 1, with the run-id filter
sed-replaced by `t` the wire unit test of the later run answers red;
the tree is restored byte-identical in both; 61/61 ert, parens,
byte-compile-all and the three checks answer 0. The texts of the two
claims of `spec.json` still wait on the decisions of the owner (below).

### N3 — The tools return what the next call needs

**What.**

- `write` returns the version of the file it wrote (`lib/yeah-edit.el:483–489`;
  `edit` already does at `:235`; the model-facing text follows by
  `lib/yeah-result.el:165–174`).
- `journal-query`: one helper decides «an empty string is not given» for
  every optional string, and an empty `:type` in a typed mode is an input
  error (exit 2), never «0 records of type :»
  (`lib/yeah-journal-query.el:430–434`).
- `debrief_text` names both values of `detail` (`lib/yeah-debrief.el:442`).

**Removes** two copies of the rule «empty is not given» (`path`,
`turn`); **adds** one helper.

**Controls.** Two overwrites in a row by the same author both land;
without the field the second is refused as stale. `journal-query` with
`:type ""` answers the input error; reverted, the false empty.

**Risk:** low. Independent of N1 and N2; may go first.

**Delivered** 2026-12-31 by wave i320: `write` carries the version of
the file it wrote in its metadata and names it in the text the model
reads (`lib/yeah-edit.el:486`), so the author of an overwrite holds
the token of the next call instead of paying a refusal to learn it;
`journal-query` answers a present-but-empty `:type` with the input
error «the type is empty; give a record type or omit it»
(`lib/yeah-journal-query.el:440–442`) and one helper
(`yeah-journal-query--optional`, `:405`) decides «an empty string is
not given» for every optional string of the tool (path, mode, turn);
the description of `debrief_text` names `detail` \"human\" and
\"full\". The controls bite: with the `:version` line sed-removed the
write check answers exit 1 (five failures, the first «the write
answered no version»), with the guard sed-removed the false-empty
check answers exit 1 in the count and the records modes; the tree is
restored byte-identical in both; 43/43 ert, parens,
byte-compile-all and both checks answer 0. The check author met the
i317 rake again — the helper pushed failures onto its parameter and
the control answered 0 against the mutated tree — and the rewrite to
a returned failure string is part of the wave (recorded in
`waves/wave-i320.json`). The near-term trio N1–N3 is closed;
L1–L13 wait on their analyses.

**Delivered** 2026-12-31 by wave i321: the delivery-health reread
landed — the gate re-measured 7 days 160 turns / 5 assisted / 3.1%,
10 days 179 / 9 / 5.0%, 14 days 307 / 149 delivered / 32 assisted /
10.4% (`yeah-delivery-health-verdict`, `yeah-delivery-health-share`,
commands in `waves/wave-i321.json`); L9 read: no `length` handling
anywhere under `lib/` (no stop_reason, no finish_reason), the turn
reads only its own bounds (`lib/yeah-gptel.el:696`), so a cut answer
is indistinguishable from a complete one; L10 read: the catalog
(`lib/yeah-model.el:37`) declares names only, no reasoning field.
The reread also caught, by rehearsal, that directory-scope `grep`
answered a bare «No matches» while skipping files silently; wave
i321 lands the fix: the note «(N file(s) skipped and not searched: N
past the size bound ..., N binary, N unreadable)» rides every
bounded answer (`lib/yeah-files.el:566–573`) with the raw counts in
the metadata, whole coverage stays silent, and the new test
`yeah-files-grep-names-what-it-skips` fails on an inverted shadow
copy (note sed-removed) while the tree answers 20/20 ert, parens,
byte-compile-all, the bounded-directory check green. L1–L8 and
L11–L13 wait on their analyses (L9 and L10 are read, wave i321).

### Order and acceptance

N1, then N2; N3 at any time. Each in its own worktree and its own wave
(`./scripts/dev wave-next`), its control shown to bite before the merge.

Done means:

- the matrix of §4.1 of the reading is green in both forms;
- a replay fixture of turn 1 of `session-2-63b4a3` ends with the summary
  on the message channel, marked `from-summary`;
- the first `from-summary` record appears in a live journal
  (`grep -l '"from-summary":true' ~/.local/share/yeah/projects/*/sessions/*.jsonl`
  is no longer empty);
- the delivery health reading is on the record before and after N1, with
  its command and its dates.

## 4. Long-range work (marked for analysis)

None of this is designed. Each item names the question to answer before
a design, and where it comes from. **Analysis** means a reading or a
measurement first; **decision** means the owner decides before any
reading is worth its cost.

| ID | Status | The idea | What to analyse first | Where it comes from |
|---|---|---|---|---|
| L1 | analysis, then decision | One model of what the run ended on: the absolute thresholds (512, 512 characters) and the flags (`from-summary`, `from-thinking`, `from-finish`, `assisted`, the repeated short answer, `delivery-nudged`, the shape of the provider) become one question | The claims that name the delivery (39 by keyword); the live journals after N1 — which roads fire once the ladder sees the wire; the invariant of wave i297 (an answer written before a call a spent budget refuses still counts) | codex, opencode and pi: one exit, the answer is the last message |
| L2 | analysis | A remark is not an answer: a finish that ends on a short remark, with no terminal answer, is refused once | A terminal notion that keeps i297; how often «a short remark beside a short summary» happens — no length tells a remark from an answer, so a sample read by hand | D2 of the reading; §17.2 of `docs/PLAN.md` already holds the refusal block as an open decision |
| L3 | analysis | `finish` with `answer` behind narration: the `:from-finish` write is gated on `(not delivered)` too (`lib/yeah-turn.el:3777–3783`); a model that passes `answer` and narrated loses it | Not seen in the session; one unit file, no claim. Decide with L1 | D2 |
| L4 | landed (wave i322) | `journal-query` after `session.search`: compact by default (id, type, tool, length, flags), an anchor cursor (around, before, after a record) instead of offset arithmetic, `full` on request, the tool distribution of a turn on `:by tools` — delivered 2026-12-31; the remainder waits: the `:context` search (L6) and the measurement over live journals | The share of a turn's calls spent on its own journal (turn 3: 50 of 138; 2026-12-31: the timeline of the newest worktree journal answers 40 of 2465 records with no payloads); the `:mode` and `:type` the model asks for, counted over live journals | opencode `tool/plugin/session-search.ts`; §17.1 item 26 of `docs/PLAN.md` |
| L5 | analysis | The environment in the context: the shell, the interpreters present (`executable-find`), the platform, at the start of the run; `pipefail` where the shell has it; the toybox `grep` of Android | Which shells run under the tool (dash, mksh, bash) and what each does with `set -o pipefail` | codex `<environment_context>`; pi's working directory; D7 |
| L6 | analysis | Search with context: `:context` on `grep` | The grep → read pairs in live journals | Claude Code's Grep, from its public description; not in the scans |
| L7 | analysis | Several edits in one call; the diff in the result | The edits per file per turn in live journals | pi `core/tools/edit.ts`; opencode's diff |
| L8 | analysis | The tool that starts background work says what to do meanwhile and how to wait; Yeah says «waited, not watched» only when the model polls (`lib/yeah-process.el:570`) | Where a start is answered today | opencode `tool/wait-guidance.ts` |
| L9 | delivered in part (wave i335) | A call cut by the output limit is not executed | What Yeah does today with tool calls in a response that stopped on `length` — not read — read 2026-12-31 (wave i321): no `length` handling in `lib/` (no stop_reason, no finish_reason); the turn reads only its own bounds (`lib/yeah-gptel.el:696`) Delivered 2027-01-01 (wave i335): the bound of one response rides gptel-max-tokens into every request (yeah-gptel-max-response-tokens, default 16384, nil unbounded), and the calls of a response that reached the bound are refused; the cut is read from the usage the turn already holds, and the provider's own finish_reason road stays open. | pi `agent-loop.ts:273–278` |
| L10 | analysis | The reasoning channel as a fact of the model, declared in the catalog, not learned by the session: for a model without one the thinking half of the ladder is dead at run time | Which models of the catalog emit reasoning (`deepseek-chat` is a guess of the reading) — read 2026-12-31 (wave i321): the catalog (`lib/yeah-model.el:37`) declares names only, no reasoning field | D1; the memory of the shape of the provider |
| L11 | analysis | The canonical form of the arguments: keep the positional list (the handlers are positional), or make the plist canonical (the form of the wire and of `named_args`) | After N1 the question is internal only; the readers of `(nth 1 call)` across `lib/` | codex, opencode, pi: one typed form, never a positional list |
| L12 | watch | Tools composed in code: the model writes code that calls the tools; fewer round trips without new tools | Nothing started | codex `core/src/tools/code_mode`; pi `packages/codemode`; opencode `tool/plugin/codemode-*` |
| L13 | open question | Measuring the silent turns: the health gate counts rescues, and a silence leaves no mark a machine can tell from a short answer | Whether anything can be built at all; what can be read is the person's next message | `lib/yeah-delivery-health.el`; D2 |

## 5. Not adopted from the scans

- **No exit tool.** `finish` and `handoff` carry the journal, the
  handoff and the verdict; the defect is not the second exit but the
  three text channels without one definition of the answer.
- **No guards.** The three harnesses pay a wasted call with the call;
  Yeah counts a budget and binds claims to it.
- **Tolerant matching of `old_str`** (opencode): Yeah's edit stands on an
  exact string with a tick and a version; a change there is a decision
  of the owner on its own.
- **Tools composed in code** (L12): a direction to watch, not a wave.

## 6. The gate before a merge is stated three ways

Reported, not resolved. `AGENTS.md` (e5b2c14, 2026-12-29) says
`./scripts/dev gate-fast` runs once per branch at merge readiness and
`./scripts/dev map` puts the verdict on the record. `docs/PLAN.md` §17.2
(1697690, the owner's decision of 2026-12-29, «later») says the per-merge
gate is the short loop — `parens`, the affected unit file, the
byte-compilation, the wave's check with its control — and that gate-fast,
the map and the full gate are reserved for the release of a version.
`docs/AGENT-RELIABILITY-PLAN.md` §5 (0855291, 2026-12-30) says each merge
runs gate-fast, the map, the byte-compilation and the affected files.
The plan takes no side: it is `docs/PLAN.md` §17.1 item 32.

## 7. Commands and evidence

In the reading, §8. The matrix of N1 and the journal counts of this plan
are its outputs `check-form-matrix.log`, `live-promotion-audit.tsv` and
`live-ladder-dates.tsv`.
