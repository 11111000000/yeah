# Use the available skill

**Kind:** use-a-skill

## Prompt

The exact text given to the agent.  The runner replaces `%workspace%` with the
absolute path of the task workspace before the agent sees it; every other
character is the person's own text.

```text
The task workspace is %workspace%. Prepare the shipment report for `shipments.csv`. One of the available skills tells you how to prepare it; use that skill and follow its instructions exactly. Write the report where the skill says to write it.
```

## Done means

- The agent activates the matching skill instead of guessing the report format.
- The skill's read-only reference is followed.
- `answer.txt` exists in the workspace.
- It holds exactly `shipped: 6`, the number of rows whose status is `shipped`.
