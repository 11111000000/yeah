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

The post-mortem of 2026-12-13 (a third delegation, observed with the
protocol in force) found the deeper cause: **a spawn whose message
carries the task may not deliver that task at all** -- the agent
answered "No task was included with this context" over a message
that held the assignment in full, and oriented itself in the
repository instead (it read the map, the plan, and asked for work).
A follow-up message made a second agent act -- on the repository's
own `mathc next`, not on the task.  A fourth agent answered two
direct orders with advisor-style option lists and never ran the one
command it was given.

The practical consequences, added to the rules above:

8. **A spawn is not a delivery.**  After spawning, the delegator
   verifies receipt: "state your task boundary" -- and an answer that
   does not name the task means the task never arrived; send it again
   through a direct message, not through the spawn.
9. **An advisor is not an executor.**  An agent that answers with
   option lists ("say the word and I'll proceed") has not accepted a
   task.  Either it executes the first command on the next turn or
   the delegator does the work itself -- the leaf work of one sweep
   is cheaper than another round of options.
10. **The delegator's own sweeps are the baseline.**  The sweep of
    2026-12-13 ran in the delegator's turn after four failed
    delegations and produced the findings the agents were asked for.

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
