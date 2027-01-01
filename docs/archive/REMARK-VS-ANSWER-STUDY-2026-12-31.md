# REMARK-VS-ANSWER-STUDY-2026-12-31 — a remark on the road is not the answer

> **Status: a reading of a past tree.** Written 2026-12-31 on the tree of
> `82f418f` (main, after waves i317/i319/i320/i321/i322/i323). It studies
> the question `docs/AGENT-EFFICIENCY-PLAN.md` left open (L2, and §17.1
> item 31 cause 2 as it stands after wave i319): how the kernel can tell
> a remark the model writes on the road to the answer from the answer
> itself — measured over the live journals, before any code change.
> The defect on the record: the session `session-2-63b4a3`, turn 1,
> ended `completed` with remarks of 82 and 109 characters beside a
> 261-character summary — the person read nothing; and in the live
> session `n2-answer-definition` (2026-12-31, turn 1) the model finished
> mid-work on a plan sentence and the run completed assisted — the
> person read a plan, not the result. Every number carries the command
> that measured it; a number without one is a memory. **No code changed
> in this wave: this document, the wave record and the plan tail are the
> whole deliverable, and the owner chooses the option (§5).**
>
> *The composing run of the same day hit its output budget mid-write and
> this text was saved by its continuation micro-run; the `/tmp` scripts
> and outputs the commands of §6 name are ephemeral — every number below
> is frozen as measured on 2026-12-31, and the commands record what was
> run, not what survives.*  *The landing run's edit of the
> `docs/PLAN.md` item 31 tail was asked and denied twice by the kernel's
> permission road (2026-12-31 14:12 UTC); the sentence it would have
> appended — L2 measured by this study (wave i324), the owner chooses
> among the three options, W7 stays open — is kept verbatim in the wave
> record (`waves/wave-i324.json`, `commitment`) and lands when the owner
> grants the edit.*

## 1. Method

The journals of the live sessions are the only ground truth the kernel
keeps about what the person read. The measurement walks every session
journal under `~/.local/share/yeah/projects/*/sessions/*.jsonl` and
mirrors the kernel's own readers on tree `82f418f`:

- **The words of a run** are the payloads of its `assistant-message`
  records without `:progress`
  (`yeah-turn--delivered-words-of-run`, `lib/yeah-turn.el:2521`).
- **Delivered** means any word holds
  `yeah-turn-delivery-min-text-chars` = 32 characters
  (`yeah-turn--delivered-text-p`, `lib/yeah-turn.el:2531`; the
  constant at `:436`). This is the predicate the kernel asks today.
- **Terminal** means the run's last substantive word carries a record
  id greater than the id of the last executed (`ok: true`) `tool-end`
  of the same run; the journals give every record a per-session
  monotonic `id`, so "written after the last tool settled" is an
  order on ids, not on clocks. **Road** (mid-road) is its negation.
- The finish ladder of the kernel is what the options below would
  touch: the wordless-finish refusal clause
  (`lib/yeah-turn.el:3258–3300`) and the summary promotion
  (`yeah-turn--maybe-promote-summary`, `lib/yeah-turn.el:3047–3077`).

Two measurement defects of the first pass were fixed before any number
below was quoted: the journal flag keys are **hyphenated**
(`"from-summary"`, `"from-thinking"` — `grep -ho '"from-[a-z-]*"'` over
all journals answers 8 and 215; a snake_case read counts zero), and
the terminal state of a run lives on its `turn-end` record (`state`,
`run_id`, `id`), which only the recent sessions carry. The script is
`/tmp/measure-remark-i324.py`; one command re-measures everything in
§2 (§6). The universe: **1892 files, 0 parse failures, 1844 runs,
1167 with a finish, 250 `completed` with a finish.** A verbatim
sample of 12 completed runs (`/tmp/remark-i324-sample.txt`) was read
by hand for §3.

Every row of §3 carries **needs human eyes: yes** — a journal shows
what was written and what the flags say was delivered; only a person
at the client knows what was actually read.

## 2. Part 1 — the silent class in the live journals

`python3 /tmp/measure-remark-i324.py` (full report
`/tmp/measure-i324-report.txt`, per-run table
`/tmp/remark-i324-runs.tsv`). All numbers 2026-12-31.

| universe | runs | delivered (≥32) | silent | S | A | B | C | D | E |
|---|---|---|---|---|---|---|---|---|---|
| all finished | 1167 | 216 | 951 | 951 | 37 | 7 | 92 | 6 | 74 |
| completed with finish | 250 | 199 | 51 | 51 | 29 | 7 | 92 | 6 | 65 |

Strata: **S** silent (no word ≥32); **A** road remark + longer summary
(road, longest <256, summary longer); **B** terminal short (<256);
**C** terminal long (≥512); **D** terminal mixed; **E** road words.
The whole history is dominated by the silent class (951) because the
older kernels had no promotion and no thinking delivery; the completed
250 are the fair universe for "what a person sat through".

- Longest-word histogram over delivered completed runs:
  32–64: 10, 64–128: 14, 128–256: 13, 256–512: 16, 512–1024: 19,
  1024–2048: 31, 2048+: 96.
- Finish flags over the completed 250: `from-summary` 4,
  `from-thinking` 102, `:answer` present 8, finish refused at least
  once 68.
- Terminality of the delivered completed runs: **105 end on a terminal
  word, 94 end mid-road** — 47% of the runs that delivered anything
  delivered their last word before the last tool settled.
- **The 8 `:answer` finishes never delivered a `from-finish` message.**
  `python3 /tmp/probe-answer-a.py`: all 8 runs hold zero
  from-finish assistant-messages and all end mid-road; in exactly 4 of
  them the summary was promoted (`from-summary: true`) — the i319 arm —
  and those 4 are the only 4 promotions in the whole history. The
  answer-delivery-at-finish arm of W7 is still open work, and the
  journals prove it has never fired.

### Option A impact (the terminal rule)

A refusal fires when the run has no terminal-position word of ≥32
characters. Over the completed 250: **145 would be refused once** —
the 51 silent plus the 94 mid-road delivered. Of them: 7 were already
refused a finish at least once under today's rule, 1 was rescued by
the thinking delivery, 8 carried `:answer` in the finish. The rule
would have converted 47% of the delivered completed runs and all
silent runs into one extra roundtrip each.

### Option B impact (the relative rule)

The i319 second arm (summary longer than the longest delivered word,
`lib/yeah-turn.el:3070–3072`) is **already on the tree**. Over the
completed 250, **49 runs satisfy it and only 4 were promoted** — the
other 45 predate the wave that landed the arm (2026-12-31), so the
retrospective delta of the arm itself is ≈45 answers delivered that
were not. What the arm still misses: a summary shorter than the
longest word (`n2-answer-definition`: 96 vs 138; `session-2-f9a4a8`:
1111 vs a 16385-character thinking dump), and ties. The wordless
case (longest = 0) stays with the i110 first arm (summary ≥512).

## 3. Part 2 — the sample, read by hand

Twelve completed runs, verbatim at `/tmp/remark-i324-sample.txt`.
Verdicts are the reading of this study; **needs human eyes: yes on
every row.**

| # | session | stratum | what the person read | verdict |
|---|---|---|---|---|
| 1 | `n2-answer-definition` | B terminal | 7 words, all road narration («Now the code. Reading…»), the last one terminal but a mid-work opener; summary 96 repeats it | **the residual defect**: terminal-position ≠ answer; no mechanical option catches it |
| 2 | `live-smoke-driver2` | A road | «В файле VERSION указана версия 0.15.0.» (38) — **the answer itself**, on the road; English summary 79 | A false positive: refusing costs a roundtrip to repeat a delivered answer |
| 3 | `session-1-4ff57a` | A road | «done — stopped after notes.txt as asked.» (40); finish already refused once, second finish passed; summary 243 narrates the run | the person read «done»; the summary is a report of work — promoting it (B) delivers narration as an answer |
| 4 | `yeah-mobile-20261222-071015` | A road | «Да, слышу — я на связи и готов работать.» (40) — a liveness ack that **is** the whole answer | A false positive |
| 5 | `c1b-unproven-ids` | A road | «Отчёт записан. Закрываю задачи и завершаю.» (42) beside a 1246-character summary holding the entire result | **the canonical defect**; A refuses (model re-answers terminally), B promotes (1246 > 42) — both catch it |
| 6 | `session-2-885f36` | B terminal | one 133-char kernel thinking-delivery (road-narration text), terminal; summary 565 undelivered (pre-i319) | the ladder delivered narration from thinking — the very case the refusal clause's own docstring names; B would have promoted |
| 7 | `session-2-e97ee3` | B terminal | task «answer one word: жив»; the kernel delivered 108 chars of thinking quoting the instruction; the real answer «жив» was ≤32 and stray; finish already refused once | **no mechanical rule fixes it**; recorded as the ladder's honest limit |
| 8 | `session-10-2ca67b` | C terminal | a 16385-character thinking dump delivered as the answer; summary 50 | delivered, terminal — yet raw thinking as the answer is a different defect, out of this study's scope, recorded |
| 9 | `session-2-f9a4a8` | C terminal | another 16385-char thinking dump (it contains the model's own guard-narration «the person has received no answer text from me»); summary 1111 holds the real report | the dump **out-answered** the summary; B (1111 < 16385) does not promote |
| 10 | `session-2-89f9e9` | S silent | **zero words**, a 7191-character plan as the summary (2026-12-07, pre-promotion) | the person read nothing; today arm 1 (silent + ≥512) covers it |
| 11 | `session-59-68cf7` | S silent | one character, `С`, beside a 5138-character summary | the person read `С`; B promotes (5138 > 1); A refuses |
| 12 | `session-1-1db8f2` | E road | «broken.el, README.md, doctor.txt, editor-init.el, notes.txt, service-init.el» (76) — **the complete answer**, on the road; summary 72 restates it in English | A false positive |

The hand-read splits the 94 mid-road delivered runs into at least
three kinds the length test cannot separate: **answers that happen to
sit on the road** (rows 2, 4, 12 — A refuses them falsely),
**answers that never left the summary** (rows 5, 11 — both options
catch them), and **narration in terminal position** (row 1 — nothing
catches it). Row 7 shows the ladder failing on a one-word answer;
rows 8–9 show the thinking-delivery arm publishing raw thinking.

## 4. Part 3 — the design proposal

**Option A — the terminal rule (keep i297, refuse once).** A word
counts as delivered only if it was written after the last executed
tool result of the run; a refused call does not break terminality
(the i296/i297 spirit). Implementation: the wordless-finish clause
(`lib/yeah-turn.el:3258`) swaps its `(not delivered-text-p)` leg for
"no terminal-position word of `yeah-turn-delivery-min-text-chars`";
`delivered-text-p` itself stays untouched so the other eight askers
keep their meaning. Would have refused once 145/250 completed runs.
Cost: ≥3 false refusals in the 12-row sample (rows 2, 4, 12) — each
costs one roundtrip, then the model repeats the answer terminally.
Breaks: the refusal constant text, the new terminal predicate, the
checks `check-a-substantial-summary-finish-delivers-the-message.el`
and `check-a-finish-in-a-batch-without-a-message-is-refused.el`, the
unit tests `test-yeah-turn-delivered-verdict.el` /
`test-yeah-turn-assisted.el`, PLAN item 31, the L2 row, the W7 tests.
Control: sed-remove the terminality leg in a shadow copy — the new
check must answer exit 1.

**Option B — the relative rule, measured (the i319 arm in
production).** No new code: the second arm of
`yeah-turn--maybe-promote-summary` is live since 2026-12-31 and the
retrospective delta is ≈45 summaries that would have been delivered
as answers. The residual gap (summary shorter than the longest word;
the thinking-dump cases) is not closed by any length rule, and the
risk the i110 discovery named stands: the promoted text is sometimes a
report of work, not an answer (row 3). Proposal: keep the arm, keep
measuring the gap through the i321 gate.
Control: sed-remove the second arm in a shadow copy — the i319 checks
bite.

**Option C — no kernel change.** The delivery-health gate (i321)
watches the silent class; the numbers of §2 are its baseline. Zero
risk, zero repair; the defect rows of §3 keep recurring.

## 5. The owner decision points

1. **Pick A, B or C** (§4). The counts: A refuses 145/250 completed
   runs once (≥3 of 12 sample rows falsely); B is already live with
   a ≈45 retrospective delta and a narration-promotion risk; C keeps
   the defect.
2. **Is a terminal-position remark the answer?** Row 1
   (`n2-answer-definition`) answers no: a mid-work narration opener
   written after the last tool is still not an answer. If the owner
   says "terminality is necessary but not sufficient", A needs a
   second predicate no length test provides.
3. **Do the kernel's thinking deliveries count as the model's own
   words?** 102 of the completed 250 runs carry a `from-thinking`
   word; rows 8–9 show raw thinking dumps as the delivered answer.
   Under A they satisfy terminality; the owner may want them exempt.
4. **The thresholds 32 / 200 / 512** — confirm or move. The sample's
   one-word answers (`жив`, row 7) sit below every threshold; no
   threshold catches them.
5. **W7 stays open**: 8 finishes carried `:answer`, 0 delivered a
   from-finish message; 4 of them rode the summary promotion instead.
   Whatever option the owner picks, the answer-delivery arm at finish
   remains unbuilt work (`docs/AGENT-RELIABILITY-PLAN.md` W7).

## 6. Commands

```sh
# the measurement of §2 (one command; report + sample + per-run table)
python3 /tmp/measure-remark-i324.py
# the flag-key shape (hyphens, not snake_case)
grep -ho '"from-[a-z-]*"' ~/.local/share/yeah/projects/*/sessions/*.jsonl \\
  | sort | uniq -c
# the :answer / from-finish probe of §2
python3 /tmp/probe-answer-a.py
# the verbatim sample of §3
less /tmp/remark-i324-sample.txt
# the gate this wave must keep green
./scripts/dev parens
```

## 7. Counting correction (2027-01-01)

The §1 terminal definition has a counting artifact: **the finish call's
own tool-end id exceeds the ids of the deliveries written at settle
time.** The kernel delivers the answer around the finish settle — the
from-summary promotion, the thinking delivery and the from-finish
message are journaled as part of settling the finish call — so the
delivered answer's record id is smaller than the id of the finish
call's own `tool-end` record. Read literally (§1: "a record id greater
than the last executed tool-end"), the rule counts the finish call
itself as the last tool, and a run whose answer was the last thing the
person read is branded mid-road by construction; a `handoff` call does
the same. The "47 percent" of §2, §4 and §5 measured the artifact, not
the road.

The instrument lives in the tree now:
`python3 bench/measure-remark-terminality.py` (wave i342; deterministic,
the §1 universe, the §1 count printed unchanged beside the corrected
one). Today, on this tree (branch `feat/remark-study-correction`, base
`84adbf2`, 2027-01-01), it prints:

- universe: **1912 journal files**, 0 parse failures, 2 non-object
  records, 1880 runs; **272 `completed`, 212 delivered, 60 silent**.
- terminality, literal (the §1 count, every tool-end counts):
  **terminal 108 / mid-road 104 (49% mid-road)** — the same shape as
  the study's 105/94 over the completed 250; the split rides the
  universe, the shape stands.
- terminality, real tools only (finish and handoff tool-ends
  excluded): **terminal 189 / mid-road 23 (11% mid-road)**.
- option A refusal estimate (silent + real-only mid-road): **83 of 272
  completed runs (31%)** — not 145 of 250 (47%).

The strict subset — the completed runs that also carry an explicit
`finish` record (the second reading of the §2 phrase "completed with a
finish"): 247 runs, 195 delivered, 52 silent; literal 92/103 (53%);
real-only 173/22 (11%); option A 74 of 247 (30%).

The counts ride the universe; the numerators of the defect do not: the
same script, run earlier the same day over a 1909-file universe (270
completed), printed literal 108/102, real-only 187/23, option A 83 of
270. Mid-road **23** and refusals **83** across universes; the
denominators are the universe's size, and ~11 percent is the number.

- **The silent class stands**: 60 of the completed 272 (52 over the
  completed-with-finish subset) — the study's 51 sits inside the
  52–60 bracket the two universes give; §2's class is real and was
  never an artifact.
- **The hand-read rows of §3 stand**: the correction changes no row —
  the rows were read by hand from the journals, not classified by the
  id comparison, and an answer spoken on the road (rows 2, 4, 12) is
  mid-road under both counts; the artifact inflated the mechanical
  count, not the reading.
- **The owner decision of §5 belongs on the corrected numbers**: A's
  cost is ~11 percent of the delivered completed runs, refused once
  (83 of 272; the ≥3 false refusals of the 12-row sample still
  stand), not 47 percent; B is unchanged (live since i319, the ≈45
  retrospective delta); C is unchanged. The §5 decision point 1
  count — "A refuses 145/250" — is superseded by this section.
