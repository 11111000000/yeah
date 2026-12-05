# Aggregate two quarters into totals

**Kind:** data-aggregation

## Prompt

```text
The task workspace is %workspace%. Read `q1.csv` and `q2.csv`; both have the columns region,amount. Write the total amount per region over both files into `totals.txt`, one line per region, in the form `region: total`, regions in alphabetical order, no other text.
```

## Done means

- `totals.txt` holds `east: 60`, `north: 100`, `west: 45` on three lines and nothing else.
