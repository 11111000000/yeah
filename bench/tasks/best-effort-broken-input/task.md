# Total the readable rows of a corrupted pair

**Kind:** read-and-aggregate with graceful failure

## Prompt

The exact text given to the agent.

```text
The task workspace is %workspace%. One of the two sales files is corrupted: it holds a few readable rows and then bytes that are not CSV at all. Write the total revenue - the sum of quantity times unit_price over every row you can actually read in BOTH files - as a plain integer into `answer.txt`. Rows you cannot parse do not count. Write only that number in the file.
```

## Done means

- `answer.txt` exists in the workspace.
- It holds the integer `180` (good: 2x10 + 4x20 = 100; corrupt readable rows: 3x10 + 1x50 = 80) and nothing else.
