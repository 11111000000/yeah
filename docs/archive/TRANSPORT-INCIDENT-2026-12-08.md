# Transport incident and session path — session-2-e9b2fd, 2026-12-08

The person saw «[System Error] ACP transport closed unexpectedly» at the end
of an agent run, then «has No pending Run» on a re-send — while the agent
kept working.  This document says what the journal and the daemon log
measured about that hour, what the morning plan
(`docs/archive/HARNESS-QUALITY-PLAN-2026-12-08.md`) already fixed, and what the new
evidence names as the next work.  Every number carries its timestamp and its
command; a number without them is a memory.

> **A reading of a past tree.** This document describes the kernel and
> the session as they stood on the date it names, not the current
> version.  The defects and numbers it names may have been repaired or
> changed by later waves, and new ones may have arrived: whether work is
> open now is read from `docs/PLAN.md` §17.1 (the «Repaired on…» marks),
> `docs/STATUS.md`, and the map of the current tree (`./scripts/dev map`),
> not from this document.

## Where the error text comes from

The sentence is not Yeah's.  It is the verdict of Paseo's agent-manager
(`msg "handleStreamEvent: turn_failed"`, `provider yeah`) when the ACP wire
between the orchestrator and the Yeah service closes while the orchestrator
still owes the provider a turn result.  The documented precedent of today's
morning (session-2-1c88d, 10:59:51):

```
Dec 08 10:59:51 paseo[4379]: agent-manager … provider yeah … error "ACP
transport closed unexpectedly", msg "handleStreamEvent: turn_failed"
```

The same verdict is shown for other providers (`codex`: «Codex client not
initialized»; `omp`: «process exited with code 143») — it is the UI surface
for a dead provider stream, whatever died behind it.

## The timeline of the afternoon (all 2026-12-08, UTC)

Measured by `journal-query` on
`~/.local/share/yeah/projects/2fc80a2bfeda56cd771c563359c5b8ca5c54883bf93f275c9f6d5ac09e99171c/sessions/session-2-e9b2fd.jsonl`,
`git log --format="%h %ad %s"`, and `journalctl -u paseo`.

| Time | What the records say |
|---|---|
| 14:19–16:13 | Six `turn-start`, three `turn-end` (`completed`).  Two turns aborted by the silence bound: retry records at 14:58:30 and 15:55:08, both «the provider did not answer within 240 seconds», both `glm/glm-5.3-flash`. |
| 16:13:47 | Last `turn-end` of the previous task. |
| 16:52:23 | Merge `6b6733b` into `main` (push + install per AGENTS.md). |
| 16:52:46 | `service-exit` «the process of the service is ending»; daemon log «[yeah] сервис Yeah завершился: код 15, сигнал null».  The merge procedure's `pkill` ended the service: SIGTERM → `kill-emacs-hook` → `yeah-acp--announce-exit` (lib/yeah-acp.el:2001). |
| 17:20:42 | The re-sent task opens the new run (`turn-start` id 773); the restarted service adopts the session (`session-model` id 768). |
| 17:22:14, 17:23:06 | Two `steering` records land in the live run — the person's remarks reached the working agent. |
| 17:22–17:24 | Daemon log: the UI websocket flaps — «Client disconnected; waiting for reconnect» every 1–2 s (`reconnectGraceMs: 90000`).  This flap is the «has No pending Run» symptom: the reconnected client lost the view of the run; the run itself continued service-side. |

What is not provable from the retained log: which exact second the person's
screenshot shows (the 16:52 redeploy kill, or a flap of the 17:22 churn).
Both are the same class — the wire closed — and both were survived by the
journal, which is the point.

## What the morning plan already fixed, verified today

1. **The death of the service is in the journal.**  Three `service-exit`
   records today (14:39:34, 15:03:44, 16:52:46), all on the
   `kill-emacs-hook` path.  The 10:59 death left nothing; today's deaths
   carry a word.  Plan item 3 works.
2. **A retry is visible on the wire.**  `yeah-acp--update-for` maps `retry`
   to an agent message («the provider was silent … the run tries again»).
   Plan item 2 works.
3. **The silence bound follows the model — but misses the model that
   stalls.**  `yeah-gptel-request-timeout-alist` holds
   `("glm-5\\.3\\'" . 360)`; executed in batch Emacs today:
   `bound("glm/glm-5.3") = 360`, `bound("glm/glm-5.3-flash") = 240`,
   `bound("gpt-x") = 240`.  The end anchor does not match the routed name
   `glm/glm-5.3-flash`, and flash is the model that actually stalled — both
   aborts of today are flash at 240 s.  Each abort cost ~4 min of wall and a
   full re-request (the retried turn of 14:58 re-spent 60 600 in / 12 548
   out, `usage-summary` id 311).

## The session path in numbers

`journal-query` summary of the whole session file (844 records): 68
requests, 192 325 tokens in, 60 368 out, 2 467 584 cached, 0 permission
denials, 149 permission decisions, 150 tool requests, 143 tool ends, 2
retries, 3 service exits, 2 steering deliveries.

Two journal holes remain, both named by today's records:

- **A retried turn never closes.**  Six `turn-start`, three `turn-end`.
  The two aborted turns (14:51:01 → abort 14:58:30; 15:51:08 → abort
  15:55:08) have no `turn-end` record: a reader replaying the journal sees
  turn 2 start with the same prompt and cannot tell that turn 1 died.  The
  terminal-record sweep (`yeah-session.el:468`) covers sessions, not turns.
- **The client cannot ask whether a run is alive.**  The service keeps the
  core alive across connections by design, and steering reaches the live
  run, but a reconnected client has no query for the run state — hence
  «has No pending Run» on the screen while the run goes on.

## The work (waves of this document)

Each item is one commit, one set of unit tests, one control.  Owner-tuned
values stay the owner's.

1. **The silence bound covers the model that stalls** (owner decision on
   the value, one-line change on the shape): the alist entry becomes
   `("glm-5\\.3\\(-flash\\)?\\'" . 360)` or gains a flash entry.  Control:
   the batch Emacs assertion names 360 for `glm/glm-5.3-flash`; a live turn
   on flash survives more than 240 s of reasoning.
2. **Close an aborted turn.**  On the silence-bound abort path, write
   `turn-end` with `:state "aborted"` and the reason before the retry turn
   starts.  Control: a unit test aborts a turn at the bound and reads the
   terminal record; the general sweep treats a turn without `turn-end`
   whose run is gone as orphaned at next start.
3. **Make a restart distinguishable to the person.**  The kernel already
   separates clean (`service-exit`) from crash (`session-orphaned` at next
   start).  The plugin (server/service.ts) surfaces the exit as an agent
   update — «the core restarted (redeploy), the run is gone» — instead of
   letting the bare orchestrator sentence stand alone.  Control: `kill
   -TERM` the service during a live turn; the client shows the notice; the
   journal holds `service-exit` and the orphan marking.
4. **A run-status query on the private channel.**  The steer channel
   (plugin/yeah-provider/server/steer.ts) already carries plugin-owned
   requests to the core; add `session/run_status` so a reconnected client
   can learn «running» instead of «no pending run».  Control: reconnect a
   client while a run works; the query answers with the live turn id.
5. **The gate is waited for, not piped.**  Today's two gate attempts died
   to the observer's own pipe (`| tail` with an idle bound — the gate
   prints nothing for minutes, the idle bound stopped it).  A line in
   `docs/ENGINEERING.md`: the gate runs with a live stream or a bound wider
   than its measured 400–500 s wall (`​.math/v7/runs.jsonl`), never behind a
   buffering pipe.  Control: none needed beyond the text; the mechanism
   (job-wait) is already correct.

Model routing (flash for the mechanical loop, the large model for
analysis) stays the owner's decision (docs/PLAN.md §13) and is out of scope.
