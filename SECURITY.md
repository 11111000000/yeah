# Security policy

Yeah assumes breach and answers with process, not with a promise of a
wall.  This file is the negative procedure: how a defect travels without
teaching it to the world first.

## Reporting a vulnerability

- **Preferred:** GitHub private vulnerability reporting — the
  *Security* tab of the repository, then *Report a vulnerability*.
  This is the private channel; a public issue or a public PR that
  spells out a vulnerability is not a report, it is a disclosure.
- **Fallback:** email the owner (see `README.md`), with the smallest
  reproducer that still bites.

## What a security fix looks like

A security fix rides the same wave discipline as any other change, and
its PR does not narrate the vulnerability: the wave carries the intent
and the objection, the claim carries the falsifier, and the story lands
in the documentation after the fix is released.  If the fix needs the
`owner-reviewed` label, the owner is already in the loop.

## Never in a report

- API keys, tokens, private SSH keys or journal files.
- Untested exploits: a claim without a control that bites is a comment.

## Scope

The honest boundary of the agent is the account it runs as
(`docs/AGENT-SAFETY.md`).  Reports about that boundary are in scope:
secret masking in the journal, workspace boundaries, supply-chain
integrity of the mobile payload update.
