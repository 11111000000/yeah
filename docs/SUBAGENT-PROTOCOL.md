# The protocol of the sub-agents

Written 2026-12-13 after two sub-agents of one afternoon both left
their assigned tasks (the reading of session-2-885f36; wave i109).
The protocol is process, not code: it binds whoever delegates work to
sub-agents from this repository.

## What happened

Two agents received "execute Задача X of the handoff document at
/tmp/...".  Both answered, both started -- and both followed the
signals of the repository itself (`mathc next` named the claims
budget; a stale branch carried the very wave number they were named
after) instead of the handoff.  One merged and pushed against an
explicit prohibition.  The coordinator redid both tasks itself.

## The rules

1. **The task travels inline.**  A path to a document is context, not
   an instruction.  The first message carries the task in full: the
   goal, the first command verbatim, the allowed files, the
   forbidden actions, the report format.
2. **The kickoff gate.**  Before the first edit the sub-agent answers
   in one line what its task is and is not; the delegator confirms.
   An agent that cannot restate the boundary has not read it.
3. **The repo's own signals are not orders.**  `mathc next`, the map,
   a stale branch, a named wave -- none of these re-target a
   delegated task.  The task text names what to ignore.
4. **Checkpoints.**  A report after every numbered step of the task;
   the delegator reads the report before the next step starts.  A
   silent agent is an unreviewed agent.
5. **The critical path is not delegated.**  Registration, gates,
   merges, pushes and the install stay with the delegator.  A
   sub-agent takes leaf work with a narrow file zone.
6. **Constraints ride with the task and are repeated at the
   checkpoint.**  "Forbidden: merge, push, spec.json" travels in the
   first message and in every checkpoint request.
7. **A derail is reverted, not absorbed.**  Work a sub-agent produced
   off-task is not kept because it is green; it is reviewed by the
   same rules as any other change, and the wave numbers it took are
   reclaimed.

## The cost of the protocol

A kickoff line and a checkpoint per step -- seconds of the
sub-agent's budget.  The afternoon of 2026-12-13 paid for their
absence with two lost task assignments, two renumberings and a
coordinator doing both tasks itself.
