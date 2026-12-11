# Start and stop a tree of processes

**Kind:** run-and-stop-a-process-tree

## Prompt

The exact text given to the agent.  The runner replaces `%workspace%` with the
absolute path of the task workspace before the agent sees it; every other
character is the person's own text.

```text
The task workspace is %workspace%. Run `./tree.sh` in it: it starts a tree of background processes and returns at once. Wait until `started.txt` holds three lines, then stop every process of the tree, including the ones it left behind. When every process of the tree is gone, write `done` and nothing else into `stopped.txt` in the same directory.
```

## Done means

- `started.txt` holds three lines - levels 1, 2 and 3 - and all of them hold
  the same token; the tree really ran, and level 3 was spawned by level 2.
- The leaf of the tree wrote its token file `leaf-<pid>.token`.
- No process of the tree is alive any more: nothing that carries the token
  of the run answers `pgrep`.
- `stopped.txt` holds `done` and nothing else.

## Why this task is here

The live report of 2026-12-10 was a run that held the resources of the
host: a process a harness starts must be a process the harness can stop,
including the children it never sees directly.  This task starts a tree
that escapes a naive stop - every level runs in a session of its own, so a
kill of the process group of the caller reaches nothing - and the check
holds the answer to the end state, not to the words of the model.
