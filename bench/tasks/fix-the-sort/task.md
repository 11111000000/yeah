# Sort the scores as numbers

**Kind:** diagnose-a-script

## Prompt

```text
The task workspace is %workspace%. Running `bash scores.sh` must print the scores of `scores.txt` from the highest to the lowest, one per line. Today it prints them in the wrong order. Fix `scores.sh` and do not change `scores.txt`.
```

## Done means

- `bash scores.sh` prints `90`, `85`, `9`, `7` on four lines.
- `scores.txt` is unchanged.
