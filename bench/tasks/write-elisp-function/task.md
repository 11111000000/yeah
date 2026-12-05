# Write the function the test waits for

**Kind:** implement-elisp

## Prompt

```text
The task workspace is %workspace%. Implement the function `count-words-in-string` in `words.el` so that the test `words-test.el` passes. The function takes one string and returns the number of words in it; a word is a run of characters that are not whitespace.
```

## Done means

- `emacs -Q --batch -L . -l words-test.el -f ert-run-tests-batch-and-exit` exits 0.
