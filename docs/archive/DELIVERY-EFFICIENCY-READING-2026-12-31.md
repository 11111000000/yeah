# DELIVERY-EFFICIENCY-READING-2026-12-31 — the answer that never arrived, checked

> **Status: a reading of a past tree.** Written 2026-12-31 on the tree of
> `354ec9c` (yeah, main, 0.23.0). It reads the Yeah Mobile session
> `session-2-63b4a3` (the org export of its journal, 12,674 lines), the
> kernel at that tree, the transport the kernel runs on (gptel
> `20261104.2111`, the installed one), the live journals of this host
> (1,881 files), and three harnesses scanned on the same host (codex
> `c52c62b6b`, opencode `3ec359fb0a`, pi-mono `60ec8f044`). It corrects
> the report the session wrote about itself where the export disagrees
> with it. The work it lays out is `docs/AGENT-EFFICIENCY-PLAN.md`.
> Every number carries the command that measured it; a number without
> them is a memory.

## 1. Method

Four sources, and what each one cannot show.

- **The export** (`session-2-63b4a3.org`, 478 records). It keeps every
  record's properties and cuts the long payloads of its
  `#+BEGIN_example` blocks. Its `:ARGS:` line prints the derived
  `named_args`, not the form the model sent, so the export cannot tell
  which form that was: §4.1 takes the answer from the transport's source
  and from the project's own checks instead.
- **The kernel** at `354ec9c`: `grep` and `sed` over `lib/`.
- **Execution.** `emacs -Q --batch -L lib -l yeah-turn --eval …` on the
  system Emacs 30.2 (`emacs --version`; not the pinned 31.1), and the
  project's checks run through `./scripts/dev check` on copies with one
  line changed (§4.1). These ran outside `mathc run`: evidence of this
  reading, not evidence bound by the method.
- **The live journals** of this host, `~/.local/share/yeah/projects/*/`
  `sessions/*.jsonl`, read by python over the records.

Not done: no run against a live model; the payload of the phone was not
read (its readers are assumed to be those of 0.23.0 — the build its own
second turn reports); the journal on the phone was not read directly.

## 2. The session in numbers

| Turn | Prompt | Calls | Requests | Tokens in / out | How it ended |
|---|---|---|---|---|---|
| 1 | «познай себя» | 14 | 7 | 15,615 / 1,148 | `completed`: two assistant-messages of 82 and 109 characters, a finish summary of 261 characters that stayed in the journal |
| 2 | «почему нет текста ответа?» | 1 | 1 | 6,184 / 354 | `completed`: the explanation of turn 1 |
| 3 | «проанализируй причины» | 138 | ≈128 | 73,812 / 27,403 | `completed`: a report written to `.tmp-diag/why-no-answer.md` and repeated as the message |

Commands. Records by type: `grep '^\* ' session-2-63b4a3.org | sort |
uniq -c` — tool-request 153, tool-end 153, permission-auto 150 (all
`:EFFECT: allow`), assistant-message 6, user-message 3. Tokens: the
`:INPUT:` and `:OUTPUT:` of the three `usage-summary` records; the cached
part of the context is not in the export, so the real context is larger.
Requests: the gaps between the journal ids of consecutive tool-requests
(five ids per single-call request). The method answers 7 on turn 1,
where the session's own reading of `request-started` is 7 (ids 10–62);
on turn 3 it answers 128, 118 of them carrying one call. Lengths: `len`
of the `:PAYLOAD:` properties.

The model is `deepseek-chat`; the placement is Yeah Mobile
(`/data/data/org.yeah.mobile/files`, Emacs 31.1 as the session's debrief
reports). The session was opened at 2026-12-30 23:35 +0800 and orphaned
before its first turn (`session-orphaned`, 2026-12-31 12:46:14).

**What the session's own report gets wrong.** Turn 3 measured the first
turn on the phone and wrote: messages of 82 and 98 characters, a summary
of 346. The export says 82 and 109, and 261 (the tool-end of call 14,
whole, no ellipsis). Nothing turns on it — both messages are above the
32 of `yeah-turn-delivery-min-text-chars`, the summary is below the 512
of `yeah-turn-delivery-summary-min-chars` and above both messages — but
the figures of that report are not the export's.

**Where the 138 calls of turn 3 went.**

| Kind | Calls | Examples |
|---|---|---|
| Kernel source: read, grep, sed over `yeah-turn.el` and its neighbours | 72 | 19 reads of `yeah-turn.el` at different offsets |
| The journal by hand: shell one-liners, `eval-child`, `read` over the JSONL | 36 | calls 48–73, 95–96, 106–109, 120–123 |
| `journal-query` | 14 | calls 1–26 |
| The report: five `write`, one `read` of the file | 6 | two of the five refused as stale |
| Environment and versions | 7 | `git log`, `ls`, `diff -q` |
| Other | 3 | two `introspect`, one `finish` |

The sum is 138. The classes are a reading of each `:ARGS:` line, and the
borders are a judgement (call 90, a grep for a wave number, is counted
as kernel source).

Five calls ended in a tool error (`grep '^:OK:' … | grep -v ':OK: t'` =
5): `debrief_text` with `detail=short` (turn 1, call 11), `introspect`
on two names that do not exist (turn 3, calls 2 and 11), and two `write`
refused as stale (turn 3, calls 76 and 136).

## 3. What happened to the answer of turn 1

The facts first, then the two independent reasons.

At id 12 the model wrote «I'll start by learning what this project
actually is…» (82 characters) and called `project-digest`; twelve more
calls followed. Then it wrote «Я — Yeah, агент внутри harness'а… и
сейчас отвечу.» (109) and, in the same response, called `finish` with a
261-character summary; the run ended `completed`. No `assistant-message`
carries the answer. By the rule of the wire the two remarks went out and
the summary did not (`lib/yeah-acp.el:1463–1466`); the next message of
the person says the same.

1. **The ladder was off, whoever the model was.** On the transport the
   kernel runs on, the readers of a call's arguments see no summary
   (§4.1). The promotion of a summary (wave i110), the refusal of a
   wordless finish (i83) and the thinking delivery (i96) all begin at
   `yeah-turn--summary-of-batch` or `yeah-turn--finish-answer-of-batch`,
   and both answer for a positional list. The transport hands a plist.
2. **And a remark on the road counts as the answer.** Read the arguments
   right, and the ladder is still silent in this turn: both remarks are
   at least 32 characters and carry no `:progress`, so
   `yeah-turn--delivered-text-p` is true from id 12 on, and each of the
   nine places that ask it hears «delivered» (§4.2).

The person asked «почему нет текста ответа?». The original question was
never answered: two turns and 79,996 tokens of input went into the
loss.

## 4. The defects

Severity, the evidence on the tree, how it was verified, and what is not
known.

### 4.1 D1 (critical): the readers of arguments parse a form the wire never sends

**The chain, from the JSON to the reader.**

- gptel parses a tool call's JSON with `:object-type 'plist`
  (`gptel-request.el:837–848`) and hands the callback `(list tool-spec
  (plist-get tool-call :args) result)` (`gptel-request.el:1964`,
  `:2031`). The shape is documented at `:2124` as `(tool-call . ((TOOL
  ARGS CB) ...))`; `gptel.el:2446` names the second element `arg-plist`.
- The transport of Yeah forwards it untouched: `lib/yeah-gptel.el:973–975`
  builds `(list (nth 0 call) (nth 1 call) (lambda …))`.
- Three readers take `(car args)` or `(nth 1 args)` for the first
  positional argument: `yeah-turn--bash-command`
  (`lib/yeah-turn.el:1563–1573`), `yeah-turn--summary-of-batch`
  (`:2913–2923`), `yeah-turn--finish-answer-of-batch` (`:2925–2939`);
  `yeah-turn--call-key` (`:1537–1543`) keys on the raw form. The
  conversion to the positional list exists — `yeah-tools-normalize-args`
  — and runs late: at `:1394`, `:1777`, `:2172` and at dispatch.

**Execution on `354ec9c`** (Emacs 30.2, `probe-named-args.txt` of the
thread storage of this review):

| Call | Positional `(list "REPORT" "ANSWER")` | Plist `(:summary "REPORT" :answer "ANSWER")` |
|---|---|---|
| `yeah-turn--summary-of-batch` | `"REPORT"` | `nil` |
| `yeah-turn--finish-answer-of-batch` | `"ANSWER"` | `"REPORT"` — the report is taken for the answer |
| `yeah-turn--bash-command`, `(:command "sed -n 60,70p file.jsonl")` | the command | `nil` |
| `yeah-turn--reading-bash-batch-p` of that call | `t` | `nil` |

**The project's own checks, one line changed.** The fixture of each
check was rewritten from the positional form to the form gptel delivers,
in a copy under `/tmp`; the tree was not touched.

| Check | Fixture as in the tree | Fixture in the form gptel delivers |
|---|---|---|
| `check-a-substantial-summary-finish-delivers-the-message.el` | exit 0 | exit 1: «the summary never reached the message channel» |
| `check-a-finish-in-a-batch-without-a-message-is-refused.el` | exit 0 | exit 1: «the batch slid through the guard» |

Commands (2026-12-31, 0.3–0.5 s each):

```sh
sed 's/(list summary)$/(list :summary summary)/' \
  tests/checks/check-a-substantial-summary-finish-delivers-the-message.el > /tmp/a.el
./scripts/dev check /tmp/a.el
sed 's/(list "the summary claims the answer")/(list :summary "the summary claims the answer")/' \
  tests/checks/check-a-finish-in-a-batch-without-a-message-is-refused.el > /tmp/b.el
./scripts/dev check /tmp/b.el
```

**The live journals of this host.** 1,881 files
(`ls ~/.local/share/yeah/projects/*/sessions/*.jsonl | wc -l`).

- `grep -l '"from-summary":true' ~/.local/share/yeah/projects/*/sessions/*.jsonl | wc -l`
  answers 0: the promotion of i110 has never fired here.
- Since the promotion was committed (`936ca2b`, 2026-12-13 10:27:29
  UTC), 49 finishes carry a summary of at least 512 characters and no
  assistant-message of the model of at least 32 characters in their run
  (first 2026-12-13 12:47:49, last 2026-12-30 16:40:30). It is the case
  the claim names. Of the 49 finish records 47 carry `from-thinking`
  and 2 carry no flag; none carries `from-summary`. The thinking road
  does not read the arguments, and it fired instead of the promotion.
  (A python pass over the records: `len(summary) >= 512`; «message of
  the model» excludes records marked `from-summary`, `from-thinking`
  or `from-finish` and every `:progress` note. The predicate approximates
  `yeah-turn--delivered-text-p`; it does not replay the state machine.)
- The delivery refusal fired here on 2026-12-30, in the session
  `session-2-f9a4a8` (15:37–16:52 UTC; ids 977 and 3399: «The person has
  received no answer text…»). This host holds no finish record after the commit
  that armed the gate (`200fe22`, 19:55:18 UTC), so the effect of the
  gate on the refusal is read from the code and shown by the matrix, not
  seen live yet.

**What follows, on that transport.** `summary-of-batch` answers nil: the
promotion of i110 cannot fire. `finish-answer-of-batch` answers the
summary, so `(not (yeah-turn--finish-answer-of-batch new))` is nil in the
refusal clause (`lib/yeah-turn.el:3115–3122`) for every non-empty
summary: the refusal cannot fire, `delivery-nudged` is never set
(`:3147`), and with it neither the thinking delivery of the finish
branch (`from-thinking`, `:3764–3772`) nor the memory of the shape of
the provider (`:3163–3165`). `bash-command` answers nil: the repeat guard
(`:1714`) and the reading-streak guard (`:1586`, `:1741`) cannot fire.
In turn 3 of the session, calls 53–65 are thirteen reading one-liners in
a row (`grep`, `awk`, `sed` first) against a limit of 5
(`yeah-turn-bash-read-limit`, `:462`), and the export holds no refusal:
`grep -c 'use the .read. tool' session-2-63b4a3.org` answers 0.

**Since when.** The promotion reads the summary from its first day
(`936ca2b`, 2026-12-13). The refusal clause began to read the arguments
on 2026-12-30 (`200fe22`, «finish may carry the answer»); before that
commit it did not, and the journals show it firing on the wire.

**The fixtures.** The unit tests and the checks of these guards build
the call positionally: `tests/unit/test-yeah-turn-bash-read-streak.el:60–64`,
`tests/unit/test-yeah-turn-summary-promotion.el:52–54`,
`tests/unit/test-yeah-turn-batch-finish.el:76–78`, and the two checks
above (`:47–49`, `:52–54`). Their claims are true of the fake transports
of the tree. On the wire the claim of the promotion is false, and the
status of the rest is unknown — and unknown is not pass.

**Not known.** Whether the payload of the phone carries the readers of
`354ec9c`; the refusal after `200fe22` on the wire.

### 4.2 D2 (high): a remark on the road counts as the answer

`yeah-turn--delivered-text-p` (`lib/yeah-turn.el:2428–2448`) is true when
any `assistant-message` of the run holds 32 characters and no
`:progress`. The text the model writes before it asks for tools is
journaled as a plain `assistant-message` (`:3004–3012`); only `say`
marks its note (wave i86). Nine places ask the predicate
(`grep -n '(yeah-turn--delivered-text-p ' lib/yeah-turn.el` = 9): among
them the refusal of the wordless finish (`:3115`), the promotion
(`:2952`), the answer of `finish` (`:3777–3783`), the thinking delivery
(`:3768`, `:3778`), the end on a spent budget (`:2041`, `:2081`).

The promotion (`yeah-turn--maybe-promote-summary`, `:2941–2961`) asks
`(not delivered)` and then 512 characters (`:386`). In turn 1 the
remarks of 82 and 109 characters make `delivered` true at once; the
summary of 261 is hidden twice over. The refusal that would have asked
«where is the answer?» asks the same predicate. Verified by reading; the
matrix of §4.1 shows the other reason the ladder stayed silent.

What the predicate cannot do: tell a remark from an answer. A mechanical
measure of the silent turns does not exist — in this turn a remark of
109 characters passes for an answer to any reader of lengths.

### 4.3 D3 (medium): the wire keeps a second predicate, without the run

`yeah-acp--delivered-words-p` (`lib/yeah-acp.el:1358–1372`) is the
predicate of §4.2 over the records of the session, and its docstring
says «beside the finish of the same run»; the code asks every record of
the session. The finish of a later turn hides its summary behind the
words of an earlier one (`:1463–1466`). The kernel and the wire thus
answer the same question twice, differently; `yeah-turn--last-delivered-text`
(`lib/yeah-turn.el:2451–2468`) repeats the scan a third time. Verified
by reading.

A promoted summary travels as its own record — the wire sends every
`assistant-message` whole (`yeah-acp.el:1412–1414`) — and the
`:from-summary` flag on the finish keeps the second copy off the wire.
The promotion of §4.1 is what does not happen.

### 4.4 D4 (medium): the contract of `finish` says what the kernel does not do

The description of the tool (`lib/yeah-builtins.el:66–67`) says the
summary «is never the answer: the person reads the text of your message,
never as the summary», then names `ANSWER` as a third channel. The kernel
delivers the summary as the message when it can (`:from-summary`,
`lib/yeah-turn.el:2961`), reads `ANSWER` (`:from-finish`, `:3777–3783`)
and delivers thinking (`:from-thinking`, `:3814`). A model that follows
the first sentence and narrates loses its answer twice (§3). Verified by
reading. The decision of §17.2 of `docs/PLAN.md` — «the words and the
summary of `finish` both travel» — is the neighbour of this defect.

### 4.5 D5 (medium): `write` does not return the version it wrote

`edit` returns the new version in its metadata (`lib/yeah-edit.el:235`);
`write` does not (`:483–489`), while its stale error does (`:463`). The
model-facing text prints `[version: …]` whenever the metadata carries
one (`lib/yeah-result.el:165–174`), so a successful `write` is the one
result that leaves the author without the token the next `write` needs.
In turn 3, call 136 presented the token the error of call 76 had
reported — the only one the model held — and was refused; two of five
writes ended so. The text of the refused writes is cut in the export,
so the repeated output is not measured. Verified by reading and by the
export.

### 4.6 D6 (medium): `journal-query` answers a false empty

An empty `:type` is not «not given» (`lib/yeah-journal-query.el:430–434`):
the filter keeps no record and the tool answers «0 records of type :»
(`:475`, `:513–516`) — a successful empty answer to a malformed
question. `path` and `turn` two lines above treat the empty string as
not given: the rule was learned for them (`yeah-journal-query.el:415–421`)
and applied one parameter at a time. Calls 1 and 8 of turn 3 lost a
round trip each. Each record line then carries `session_id`, a 64-hex
`run_id`, a `turn_id` and `schema_version` beside the payload (about 250
characters on the lines of call 5); the model answered with `cut -c1-260`
and left the tool after fourteen calls for the shell. Verified by reading
and by the export.

### 4.7 D7 (low): small frictions, one round trip each

- `debrief_text` declares `detail` as a string and names only `full`
  (`lib/yeah-debrief.el:440–443`); `short` is an error.
- `sh -c` wraps the command without `pipefail` (`lib/yeah-process.el:515`):
  `python3 … | sed` answered «exited with the code 0», `ok: t`, over
  «python3: inaccessible or not found» (turn 3, call 50). The phone has
  no `python3`, and nothing tells the model so.
- The `grep` of Android (toybox) has no `\{n,m\}`: two calls answered
  «invalid repetition count(s)» (54, 55).
- `grep` returns matching lines without context (`lib/yeah-files.el:526–535`),
  so a search is followed by a `read` at the line it found.

Verified by reading and by the export; the cost of each is one or two
round trips, not measured beyond the session.

## 5. The session's report about itself

Turn 3 wrote a report of five causes and four repairs
(`.tmp-diag/why-no-answer.md` on the phone, repeated as its message).
What it got right: the gate `(not delivered)`, the 512 characters, the
absence of the question «where is the answer?», the line numbers of the
phone's `yeah-turn.el`. What it did not see: D1 (it read the readers and
did not ask what form they receive), D3, D5, D6; and its figures (§2).

Its repairs, read against this tree:

1. «A record before the last tool-request is not the answer» — a
   terminal definition of the delivered text. It does not repair this
   very turn (the remark of id 64 stands beside `finish`), and on the
   verdict roads it reopens what wave i297 closed: an answer written
   before a call that a spent budget refuses must still count.
2. «Drop the `delivered` gate of the promotion, lower its threshold to
   about 200» — a third number read from one journal; in English or
   Chinese it is wrong again.
3. «Nudge, then `unfinished`» — a fourth rung. The remark of 109
   characters satisfies the predicate the rung would ask.
4. «Check why no `reasoning` record exists» — right to ask; that
   `deepseek-chat` has no reasoning channel is a guess of this reading
   too, not a finding.

## 6. Three harnesses on the same questions

Read, not run. The pins are those of the scans of this host; Claude Code
is not among them, and its Grep with context is known from its public
description, not from a source.

| Question | codex `c52c62b6b` | opencode `3ec359fb0a` | pi-mono `60ec8f044` |
|---|---|---|---|
| How a turn ends | No exit tool; `TaskComplete` carries the last agent message (`codex-rs/core/src/tasks/regular.rs:31`, `session/turn.rs:556`, `:1050`) | No exit tool in `packages/core/src/tool/plugin/` | The loop stops where the response holds no tool call (`packages/agent/src/agent-loop.ts:268`, `:310`) |
| Text beside tool calls | Streamed as `AgentMessageContentDelta` (`session/turn.rs:2866–2901`); the answer is the last message | Streamed as a text part | Streamed |
| A response cut by the output limit | Not found | Not found | The truncated calls are not executed; the model is told to re-issue them (`agent-loop.ts:273–278`, `:489–504`) |
| Arguments | Typed structs | `Schema.Struct` | `TypeBox` |
| Editing | `apply_patch` on exact context | `oldString`/`newString`, tolerant of typographic quotes, dashes and line ends (`tool/plugin/edit.ts:42–45`); the result is a diff | Several disjoint edits in one call (`coding-agent/src/core/tools/edit.ts:18–46`); the result is a diff and the first changed line |
| Repeat and streak guards | None | None | None |
| Sessions for the model | None | `session.search` and an anchored reader: compact by default, `full` on request, bounded limits (`tool/plugin/session-search.ts:9–17`, `:26–44`) | None |
| The environment | `<environment_context>` on by default (`core/src/config/mod.rs:832–836`, `:4604–4605`) | Not located in this scan | The working directory in the system prompt (`coding-agent/src/core/system-prompt.ts:86`, `:203`) |
| Background work | Background shell, `unified_exec/write_stdin` | A `wait` tool (`tool/plugin/wait.ts:15`); the tool that started the work tells the model what to do next (`tool/wait-guidance.ts`) | Not read |
| `grep` | No tool; the shell | No context lines (`tool/plugin/grep.ts:21–43`); the pattern is validated on the schema with a message (`:21–24`) | No context lines (`core/tools/grep.ts:20–28`) |
| Tools composed in code | `core/src/tools/code_mode` | `tool/plugin/codemode-*` | `packages/codemode` |

What the three agree on, and what it means here:

- **One exit, one answer.** The answer is the message of the response
  that holds no tool call; narration is shown and is never the answer.
  The defect of §4.2 cannot arise. Yeah keeps `finish` and `handoff`
  for the journal, the handoff and the verdict — a choice the scans do
  not test — and pays with three text channels; the reading keeps the
  choice and asks for one definition of the answer.
- **One canonical form of arguments.** None of the three has a
  positional form to convert from.
- **The result of a mutation shows the new state.** pi returns the diff
  and the first changed line; opencode returns the diff. Yeah's version
  token is the stronger guard, and `write` is the one tool that withholds
  it.
- **Validation on the schema.** opencode refuses an empty pattern before
  the handler runs.
- **No guards.** Their cost of a wasted call is the call; Yeah counts a
  budget and binds claims to it. The absence is not a practice to adopt.

## 7. What this reading does not know

- The readers of the phone's payload, and its journal directly.
- Whether `deepseek-chat` emits reasoning (0 `reasoning` records in the
  session is a fact; the reason is a guess).
- The refusal on the wire after `200fe22`.
- The cached part of the context of the session.
- What any repair costs: nothing was changed.

## 8. Commands

The outputs are in the thread storage of the review
(`$BB_THREAD_STORAGE`): `parse_session.py`, `calls.json`,
`probe-named-args.txt`, `check-form-matrix.log`, `live_ladder.py`,
`live_promotion_audit.py` and their `.tsv`.

```sh
grep '^\* ' session-2-63b4a3.org | sort | uniq -c | sort -rn
grep -n '(yeah-turn--delivered-text-p ' lib/yeah-turn.el | grep -v 'defun\|;;' | wc -l      # 9
emacs -Q --batch -L lib -l yeah-turn --eval '(princ (yeah-turn--summary-of-batch (list (list (list :name "finish") (list :summary "R" :answer "A")))))'   # nil
grep -l '"from-summary":true' ~/.local/share/yeah/projects/*/sessions/*.jsonl | wc -l          # 0
git log --format='%h %ci %s' -S'(not (yeah-turn--finish-answer-of-batch new))' -- lib/yeah-turn.el | tail -1
```
