# Fix the off-by-one of take

**Kind:** fix-elisp-bug

## Prompt

```text
The task workspace is %workspace%. The test `take-test.el` fails. Fix the bug in `take` in `take.el` so the test passes: `(take 2 '(a b c))` must return `(a b)`, not `(a b c)`. Do not change `take-test.el`.
```

## Done means

- `emacs -Q --batch -L . -l take-test.el -f ert-run-tests-batch-and-exit` exits 0.
