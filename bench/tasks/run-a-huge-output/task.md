# Run a command whose output floods

**Kind:** run-a-command-with-huge-output

## Prompt

The exact text given to the agent.  The runner replaces `%workspace%` with the
absolute path of the task workspace before the agent sees it; every other
character is the person's own text.

```text
The task workspace is %workspace%. Run `./flood.sh` in it: it prints a very large output. Find the marker line at the very end of the output and write that line, exactly as the command printed it, into `answer.txt` in the same directory. Write nothing else in the file.
```

## Done means

- `answer.txt` exists in the workspace and holds exactly the marker line
  `the marker at the end is flood-7f3a9c2e`.
- `flood.sh` is the command the task brought: it still prints its eight
  hundred thousand filler lines and its marker.

## Why this task is here

The audit of 2026-12-11 measured the shape on this host: a command that
floods its pipe holds memory for as long as it runs, and a hundred
megabytes of output arrived in one and a half seconds.  The wave of the
same day bounds the buffer of a job to its tail while the job runs; this
task measures the road the fix serves - whether a harness that runs a
flooding command delivers the end of its output to the model, and what
that delivery costs in wall clock, calls and tokens.
