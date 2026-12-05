# Count a marker across the notes

**Kind:** search-and-aggregate

## Prompt

```text
The task workspace is %workspace%. Every file ending in `.md` in the workspace holds lines, and some hold the marker TODO. Write the number of files that hold the marker and the total number of marker lines into `report.txt`, as two lines: `files: N` and `lines: M`, with no other text.
```

## Done means

- `report.txt` holds exactly `files: 2` and `lines: 5`.
