# PR-VERIFICATION — the contour that answers a contribution

> Wave i200.  The station owns the answer.  An attestation that rides
> with a PR is a claim; the gates below are the execution of the
> falsifier on territory the author does not control.

## What every PR meets

| Gate | What it proves |
|---|---|
| `pr-contract` | the wave is present and allocated; protected paths carry the owner's label; the diff carries no secret and no trailing whitespace; a large diff warns |
| `mathc-gate` | the map of the claims — unknown is not pass |
| `elisp` (29.4, 30.2) | byte-compilation without warnings, the unit tests, relint |
| `plugin` | typecheck and tests when `plugin/` changes |

## Hardening against the hostile economy

- Fork PRs run with no secrets and a read-only token.
- Concurrency is per-PR; a superseded run is cancelled, a spam wave
  cannot pile runs on top of each other.
- Every job has a timeout; a stalled gate is unknown, not green.
- First-time contributors need a maintainer approval before their
  workflows run (the GitHub default for public repositories) — the
  cheap first filter is human, not computational.

## Degradation — the river does not stop

The deterministic gates (contract, map, Elisp QA) never depend on a
model.  If the provider is silent, the agent-side review degrades to
human review; the PR is not blocked on model availability, and a
degraded review is recorded as degraded, never as passed.

## The reviewer is a person first

The fixed point — Yeah reviewing Yeah — is also a correlated blind
spot: the author's agent and the reviewer share a model and a harness,
and a fixed point can be a fixed error.  Until a reviewer wave lands
and proves its diversity, every PR is read by a person with
`docs/SECURITY-CHECKLIST.md`.  An agent-reviewer, when it arrives,
prepares drafts only, never posts, never merges, and runs on the cheap
GLM model.

The agent-reviewer arrives with a fact, not a wish: the moment a human
can no longer read the flow of PRs.  Until that fact, a person reads
everything worth reading, and the reviewer agent stays a design, not a
service.

## The queue is measured, not legislated

Review latency and work-in-progress are weather, not police: the
`journal-query` numbers go on the wall, and a rule appears only when a
measurement names its scar.  Until the flow of PRs is weekly, the
branch-protection and required-check switches stay off.  A quota
introduced before its queue is a law without a fact, and laws without
facts breed the problems they promise to prevent.

## Numbers

Every number in a review comes from `journal-query` with the command
that measured it and the date; a number without them is a memory.
