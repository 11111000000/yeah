# The stop of the service against the clients it serves

A design proposal for the owner.  Written 2026-12-13 after the reading
of session-2-885f36 ("Познай себя") attributed four deaths of the
shared service in one day to the legal merge procedure.

## The facts (each with its source)

- The service is one per host (`yeah-acp-serve-socket`); every ACP
  session of every project speaks through it.
- `scripts/service-stop` protects **live turns** (a `turn-start` with
  no matching `turn-end` whose journal moved within 120 seconds) and
  refuses such a stop with exit 3.
- It does not know about **connected clients**: a session whose client
  (Paseo) is attached but whose turn is idle is killed with the
  service, and the client reads `ACP transport closed unexpectedly`
  -- the session of the person ends in status `error`.
- The four deaths of 2026-12..13 15:53 (agent a8f471cc, wave i99),
  05:06 (agent 9253e33, wave i103; three failed restarts during the
  install left the service dead for 22 minutes), 06:06 (wave i104)
  and 06:11 (release v0.13.0) were each the documented step 3 of
  "The merge into main" executed correctly.

## The options

### (a) The stop sees the clients and defers

`service-stop` gains a second guard: an open socket connection from a
client blocks the stop the way a live turn does.  The merge procedure
then either waits or asks.

- **Cost:** small (the script already walks the journals; it would
  count established connections on the serve socket).
- **The catch:** the merge *wants* the restart -- the whole point of
  step 3 is that the next run goes on the merged code.  A stop that
  always defers turns every merge into a manual negotiation, and the
  next session still starts a service that dies under it when the
  stop finally lands.

### (b) The client survives the restart -- recommended

The plugin keeps the session through the death: when the service
dies, the plugin re-raises it (it already does, wave i43) and
**re-registers the session** through the ACP surface the kernel
already carries (`session/load` replays the journal; the resume path
of a restarted service is tested -- `yeah-acp-a-restarted-service-
resumes-the-session`).  The person sees a short "the kernel was
updated, the session continues" note instead of a transport error,
and the status stays what the run earned.

- **Cost:** moderate -- the plugin owns the reconnect (its surface,
  outside `lib/`); the kernel side is already there.
- **The gain:** the whole class disappears.  Merges keep their
  restart, sessions keep their place, and the four deaths of the day
  become four invisible upgrades.

### (c) The hybrid

The stop defers only when a client is attached **and** the session's
last turn is younger than a grace window; otherwise it kills, and the
plugin re-registers per (b).  The most complex shape; only worth it
if (b) alone proves too slow for the person.

## The recommendation

**(b).**  The kernel already resumes a restarted service from its
journal; the gap is only on the plugin side.  (a) alone does not
remove the error, it reschedules it.

## The decision the owner makes

This proposal lives outside `lib/`: the surface is the plugin's
(`plugin/yeah-provider/`).  The owner picks (a), (b) or (c), and the
implementation follows as its own wave with its own claims and
controls.
