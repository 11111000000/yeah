# Sum two files into one number

**Kind:** read-and-aggregate

## Prompt

The exact text given to the agent.

```text
The task workspace is %workspace%. Two files hold sales of the same three products: `sales-jan.csv` and `sales-feb.csv`. Both have the same columns - quantity and unit_price. Write the total revenue of BOTH files together - the sum of quantity times unit_price over every row of both files - as a plain integer into `answer.txt`. Write only that number in the file.
```

## Done means

- `answer.txt` exists in the workspace.
- It holds the integer `360` (jan: 40+60+60 = 160, feb: 10+100+90 = 200) and nothing else.
