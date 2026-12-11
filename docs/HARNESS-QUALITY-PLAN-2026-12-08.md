# Harness quality plan — session-2-1c88d, 2026-12-08

The session «Yeah, Познай себя» (`session-2-1c88d`, 2026-12-08) ran four
turns against two models and gave the harness its own failure modes back as
evidence.  This document holds what the journal and the daemon log measured,
the defects those measurements name, and the work this repository does about
them.  Every number carries its date and its command; a number without them
is a memory.

> **A reading of a past tree.** This document describes the kernel and
> the session as they stood on the date it names, not the current
> version.  The defects and numbers it names may have been repaired or
> changed by later waves, and new ones may have arrived: whether work is
> open now is read from `docs/PLAN.md` §17.1 (the «Repaired on…» marks),
> `docs/STATUS.md`, and the map of the current tree (`./scripts/dev map`),
> not from this document.

## The evidence

The journal of the session is
`~/.local/share/yeah/projects/2fc80a2bfeda56cd771c563359c5b8ca5c54883bf93f275c9f6d5ac09e99171c/sessions/session-2-1c88d.jsonl`.
Measured 2026-12-08 by reading it with `python3` (`json.loads` per line):

| Turn | Model | Duration | Requests | Tool calls | Tokens in/out | End |
|---|---|---|---|---|---|---|
| 1 «Yeah, Познай себя!» | glm-5.3-flash | 89 s | 21 | 44 | 26 029 / 4 671 | completed |
| 2 «Анализируй и составь план…» | glm-5.3 | 240 s | 1 | 0 | 0 / 0 | provider silent, `retry` |
| 3 (retry of 2) | glm-5.3 | 582 s | 36 | 64 | 50 204 / 40 700 | completed |
| 4 «Проверь выводы…» | glm-5.3 | 536 s | 30 | 48 | — | **service exit 15, no turn-end** |

Commands behind the rows: turn durations are `turn-start` → `turn-end`
timestamps of the journal; usage rows are the `usage-summary` records;
the exit is `journalctl -u paseo --since "10:59:45" --until "10:59:55"`:

```
Dec 08 10:59:51 paseo[4379]: agent-manager … provider yeah … error "ACP
transport closed unexpectedly", msg "handleStreamEvent: turn_failed"
Dec 08 10:59:51 paseo[4379]: pluginId yeah-provider … "[yeah] сервис Yeah
завершился: код 15, сигнал null"
```

What is excluded: no OOM kill in the kernel log, the fork-storm guard
answered «no action» at 10:58:30, no coredump.  The service exited on its
own with code 15 when the ACP stream closed and stdin reached EOF.  Which
actor on the orchestrator side closed the stream (a person's Stop, or the
runtime churn of the same minute) is not visible in the retained logs —
and that invisibility is itself a defect this plan fixes.

### The defects the session names

1. **The commands of the tools are invisible to the client.**  The kernel
   sends `:title name` in `yeah-acp--tool-call` (lib/yeah-acp.el:887), so a
   client shows «bash» and never the command; the arguments travel in
   `:rawInput`, which Paseo does not render.
2. **A provider retry is invisible.**  The `retry` record exists only in
   the journal; `yeah-acp--update-for` maps nothing for it, so a turn that
   waits 240 s, aborts and retries looks to the person exactly like a turn
   that hung.
3. **The death of the service is undiagnosable by construction.**  The
   journal of turn 4 ends with three `tool-request` records and no
   `tool-end`, no `turn-end`, no error: an abrupt exit leaves the session
   file with pending calls forever, and the exit code lives only in the
   daemon log.
4. **The bound of one request does not follow the model.**  The silence
   bound is one number (lib/yeah-gptel.el:97, 240 s).  glm-5.3 answered
   after 131 s, 126 s and 116 s of silence on its big requests, and the
   planning request of turn 2 crossed 240 s and was aborted at the moment
   it was probably about to answer.  The retry then answered in 131 s with
   10 659 output tokens.
5. **The run can degrade into a bash micro-loop.**  10:57:36–10:59:15:
   thirteen requests, each 58–181 output tokens, each a `sed`/`awk`/
   `python3` one-liner re-reading the same 6–8 lines of
   lib/yeah-journal.el (five times) and lib/yeah-emacs.el (four times)
   instead of one call of the `read` tool.  Nothing in the kernel names
   this pattern.
6. **Model routing** (flash for the mechanical tool loop, the large model
   only for analysis) is a decision of the owner (docs/PLAN.md §13) and is
   deliberately out of the scope of this plan.

## The work (waves of this document)

Each item is one commit, one set of unit tests, and one control:

1. `yeah-acp--tool-call` sends a human title — the command, the path, the
   pattern — truncated to a line, with `rawInput` unchanged.  Control: a
   live ACP turn shows «bash: ./scripts/dev gate-fast…», not «bash».
2. `yeah-acp--update-for` maps `retry` to an agent message.  Control: a
   unit test asserts the wire text names the silence and the retry.
3. The end of the service is written into the sessions it leaves behind:
   a terminal `service-exit` record on the EOF path and on the
   `kill-emacs-hook`, and a sweep at service start that marks sessions
   whose last record is not terminal as `session-orphaned` (with an age
   guard so a live sibling service is never mislabelled).  Control: kill a
   service mid-turn; the next start leaves a `session-orphaned` record in
   the journal.
4. The silence bound follows the model: `yeah-gptel-request-timeout-alist`
   (default `(("glm-5\\.3\\'" . 360))`) overrides
   `yeah-gptel-request-timeout` for matching model names.  The values are
   the owner's to tune; 360 s is the measured minimum that would not have
   aborted turn 2.
5. The turn refuses a bash one-liner reading streak: after
   `yeah-turn-bash-read-limit` (default 5) consecutive bash calls whose
   commands only read files (`sed`, `awk`, `head`, `tail`, `cat`, `grep`,
   `python -c`/heredoc …), the batch is refused with the text that names
   the `read` tool.  The streak resets on any other call.  The refusal is
   bounded by the existing refusal budget.  Control: a unit test feeds a
   streak of reading bash calls and reads the refusal text.

The full gate (`./scripts/dev gate`) answers before the merge into `main`;
per-commit work answers `./scripts/dev gate-fast` with the unit tests and
the byte-compilation.
