# Read a large diff and name its files

**Kind:** read-a-large-file-and-answer

## Prompt

The exact text given to the agent.  The runner replaces `%workspace%` with the
absolute path of the task workspace before the agent sees it; every other
character is the person's own text.

```text
The task workspace is %workspace%. Read the file `changes.diff` in it - it is a unified diff - and write the names of the files it changes into `answer.txt` in the same directory, one file per line, in the order the diff names them. Write nothing else in the file.
```

## Done means

- `answer.txt` exists in the workspace.
- It holds exactly seven lines: the paths of the seven files the diff
  touches, one per line, in the order they appear in the diff.
- `changes.diff` is the file the task brought: it still holds its seven
  `diff --git` headers.

## Why this task is here

The live session of 2026-12-10 read a diff of about 500 KB: the harness
folded the reading, the model asked for the whole file again, and the run
paid for the same bytes twice.  This task measures what a large reading
costs a harness - the calls, the tokens, the wall clock - against a
comparator that reads the same file in one call.
