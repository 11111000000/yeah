# Transport incident and session path — wave i124, 2026-12-14

Three Paseo sessions of the `yeah` provider died with «[System Error] ACP
transport closed unexpectedly»: `e8077870-f91d-46e0-a95f-4737a7b66fad`,
`a1a6a7a3-6713-4835-a025-bbca3af444fd`, `12987708-79bf-4742-a0a2-044e43adfed2`
(all listed 2026-12-14, cwd /home/az/Projects/yeah).  This document says what
the journals, the daemon log and the git history measured about that day;
every number carries its timestamp and the command that measured it.  It is a
reading of evidence, not a repair: no code changed in this wave.

> **A reading of a past tree.**  This document describes the kernel, the
> plugin and the orchestrator as they stood on the dates it names, not the
> current version.  The defects and numbers it names may have been repaired
> or changed by later waves: whether work is open now is read from
> `docs/PLAN.md` §17.1, `docs/STATUS.md` and the map of the current tree
> (`./scripts/dev map`), not from this document.

## Where the error text comes from

The sentence is not Yeah's.  It is the verdict of Paseo's agent-manager on a
provider stream that closed while the orchestrator still owed the provider a
turn result — the same surface the incident of 2026-12-08
(`docs/archive/TRANSPORT-INCIDENT-2026-12-08.md`) dissected.  On 2026-12-14 the
sentence appears exactly once in the day's log:

```
Dec 14 16:06:44 nixos paseo[7733]: {"level":40,...,"component":"agent-manager",
"agentId":"e8077870-f91d-46e0-a95f-4737a7b66fad","provider":"yeah",
"sessionId":"plugin:{\"version\":1,\"data\":{\"sessionId\":\"session-2-828a19\"}}",
"lifecycle":"idle","activeForegroundTurnId":null,
"error":"ACP transport closed unexpectedly","msg":"handleStreamEvent: turn_failed"}
```

Measured by `journalctl -u paseo --since '2026-12-14 00:00' --until
'2026-12-15 00:00' | grep -F 'provider":"yeah"'`: 9 lines for the whole day,
one of them this `turn_failed`.  No second yeah-provider death exists in the
log of 2026-12-14, and none on 2026-12-15 up to 12:00 UTC.

## What the three agent ids turned out to be

The task named three dead sessions.  The evidence names one dead session and
two that never reached the daemon log at all:

- **e8077870** — the only one the orchestrator ever logged.  Its kernel
  session is `session-2-828a19` (the `sessionId` field of the turn_failed
  line above).
- **a1a6a7a3** and **12987708** — absent from `journalctl -u paseo` for the
  whole retained history (`grep -E 'a1a6a7a3|12987708'` over the unit log:
  0 lines, measured 2026-12-15), absent from `paseo logs <id>` (`paseo:
  unknown agent`), and absent from the kernel journals of this project:
  every session file of the day maps to a kernel session whose header
  carries only its own id, and no header, `session-model` or
  `session-mode` record names these two ids.

The honest verdict for these two: **not proven — candidate: a session that
died before its first kernel record (or before the plugin forwarded its id
anywhere), so no journal line and no daemon line of it survives.**  The
kernel journal of a session begins with a `header` record at its first
recorded event; a session that never produced one leaves nothing behind, and
the orchestrator log of 2026-12-14 holds no yeah-provider turn for them to
correlate against.  What did NOT happen to them is provable: no
`turn_failed` for their ids exists in the unit log, so the claim «they died
with the transport error» itself is not evidenced by the machine.

## The timeline of 2026-12-14 (UTC)

Measured by `journalctl -u paseo` (plugin output lines filtered by
`сервис Yeah`), by `git log --format='%h %ad %s' --since`, and by
`journal-query` on the kernel journal of the session.

| Time | What the records say |
|---|---|
| 07:27:00 | `header` of `session-2-828a19` (kernel journal, id 0). |
| 13:43:59 | Plugin raises the service fresh («сервис Yeah: uncompressing measure.jsonl.gz...», 5 lines of plugin output). The wave-i118 work day begins. |
| 14:20:18–14:20:19 | `session-2-828a19` finishes a run cleanly: `permission-decision` on `finish`, `tool-end` of `finish`, `turn-end` `state":"completed"` (id 3854), `usage-summary` id 3855 (in 32 867 / out 48 949, glm-5.3-flash). The last words: the run's work stopped by a spent output budget; the fix, its check and the uncommitted tree are named for the next run. |
| 14:03–16:05 | UI websocket flaps continuously for one client (`cid_793d1a694cd04666936b0384b917e1d6`): 9324 connect/disconnect events in the 13:43–16:07 window (`journalctl -u paseo -o cat` filtered by the two reconnect messages), median gap 48 ms, bursts every ~10 minutes at ~150–250 events/minute (13:43–45, 13:53–55, … 16:03–05). This is the same flap class the 12-08 incident saw (reconnectGraceMs 90 000 absorbs it). |
| 15:48–15:53 | Wave i118 merges on main (`fix(turn): a spent output budget demands wrap-up` 69124bb 15:48:23; `Merge fix/i118-noise-fixture` ba7004e 15:53:19). |
| 16:06:44 | The service dies to a signal: plugin «[yeah] сервис Yeah завершился: код 15, сигнал null» at 16:06:44.897Z; the kernel journal writes `service-exit` `reason":"killed: a signal stopped the service while a client was connected"` (id 3856, timestamp 16:06:44) — the `kill-emacs-hook` word of `lib/yeah-acp.el:2193`; the agent-manager writes the turn_failed line above in the same second (16:06:44.874). The plugin re-raises after 2000 ms and the socket is back at 16:06:47.407Z («сервис Yeah поднят заново»). |
| 16:10:26 / 16:10:34 | Second death and re-raise (попытка 2, delay 8000 ms). No kernel journal records a `service-exit` for it: the restarted service had no session open yet to write into. |
| 16:40–17:53 | Wave i119 (agent self-handoff) is built and merged: commits 67c0f5c 17:13 → merge 4620cbe/0aa921b 17:31 → docs d7f7c08 17:48 → release merge d304604 18:21:39. |
| 17:53:41 / 17:54:12 | Third death and re-raise (попытка 3, delay 30 000 ms). Again no `service-exit` record: nothing was open to write it. |
| 18:21:49 | `chore(release): v0.14.0` (2491612) — the release merge of the handoff chain. |
| 18:22:10 | Fourth death: «сервис Yeah завершился: код 15» at 18:22:10.733Z, and «сервис Yeah мёртв: 3 попыт(ки) переподъёма не удержали его» at 18:22:10.736Z — the supervised restart gives up. |
| 09:06 12-15 | Last commit of the next day's morning chain before this reading (9b0bf45). |

`git log --since '2026-12-14 08:00'` shows **no merge or install procedure
inside the death window itself**: the merges nearest in time are 15:48–15:53
(13 minutes before the first death) and 17:13–18:21 (before the last two).
The four deaths therefore do not carry the 12-08 signature of a merge's
`pkill` at the exact second of the death; they are a service the host or an
outside hand stopped with SIGTERM four times in one afternoon, at 16:06:44,
16:10:26, 17:53:41 and 18:22:10 (all four lines carry «код 15, сигнал null»
— exit code 15 is the SIGTERM of Emacs' `kill-emacs` path).

## Verdict per session

1. **e8077870 (kernel session-2-828a19) — proven: the orchestrator surface
   of a service the host killed with SIGTERM at 16:06:44, into a
   continuously flapping UI websocket.**  Proof: the kernel journal's
   `service-exit` (id 3856, 16:06:44, «killed: a signal…», the
   `kill-emacs-hook` path) is the same second as the plugin's «сервис Yeah
   завершился: код 15» and the agent-manager's turn_failed line.  The turn
   it owed was already over (turn-end completed at 14:20:19), so the run's
   work was not lost; the transport error the person saw is the wire's
   verdict, not the death of a live run.  The flap (9324 events, median gap
   48 ms) is the noise floor of the same window, not the cause: the service
   died to code 15, and the flapping client kept being re-attached all day
   without killing any turn.
2. **a1a6a7a3 — not proven.**  The id is absent from the unit log, from
   `paseo logs`, and from the kernel journals.  Candidate: a session that
   died before its first kernel record, or an id of the orchestrator's own
   bookkeeping that never reached the provider.  The claim that it died «with
   the transport error» has no machine evidence.
3. **12987708 — not proven.**  Same absence, same candidates, same caution.

What class is this, then?  **The known class, not a new one.**  The 12-08
incident already named SIGTERM-at-redeploy as the cause of «ACP transport
closed unexpectedly» and showed the journal surviving it.  The new evidence
adds two facts: (a) the plugin's supervisor (waves i43 and the supervised
restart, `plugin/yeah-provider/server/service.ts:252`) re-raises the service
three times with growing delays and reports its surrender — that machinery
fired four times on 2026-12-14 and worked as designed; (b) a restarted
service that has no open session writes no `service-exit` anywhere, so two
of the four deaths of that day exist only as plugin lines in the unit log —
the kernel journal cannot record a death of a service that holds nothing.

## What already holds, and what is still open

- **The restart resumes the session by its journal** — the claim
  `a-restarted-service-resumes-the-session-by-its-journal` (spec.json,
  active) covers the session-2-828a19 shape: the re-sent prompt after a
  restart continues from the journal.  Not exercised by this incident (the
  person did not re-send), but the machinery the 12-08 report verified holds.
- **The plugin raises a dead service on its own** (wave i43, supervisor
  lines «поднимаем новый через N мс (попытка k)» ×3, «поднят заново» ×3,
  and the surrender line) — held, with the counts of 2026-12-14 above.
- **The death of a service with a live client is in the journal** — held:
  `service-exit` id 3856 is exactly the word the 12-08 plan promised.
- **Still open, named honestly:** (1) a death of a service *without* an
  open session leaves no kernel record — the kernel journal cannot say «the
  service died at 16:10 and 17:53», the unit log must be correlated to know;
  (2) the two unproven ids a1a6a7a3 and 12987708 show that a Paseo session
  can exist with no trace in the kernel and no trace in the daemon log —
  what the person was shown for them and why they surfaced in the task is
  outside the machine's evidence; (3) the UI websocket flap of ~9.3 k
  reconnect events per 2.5 hours is chronic (it also filled the 12-08
  report) and belongs to the orchestrator, not to this repository.

No defect of the kernel or of the plugin is named by this evidence: the
kernel recorded its death honestly, the plugin re-raised the service, and
the transport error came from an outside SIGTERM, the class of 12-08.
Nothing to repair silently, no wave candidate opened.
