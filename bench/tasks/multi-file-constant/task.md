# Change a constant that two files share

**Kind:** multi-file-edit

## Prompt

```text
The task workspace is %workspace%. The constant MAX_RETRIES in `config.py` is 3; the function `retry_limit` in `worker.py` reads it. Change the constant to 5 in `config.py` only, so that `python3 -c "import config, worker; print(worker.retry_limit())"` prints 5. Do not change `worker.py`.
```

## Done means

- `worker.retry_limit()` returns 5.
- `worker.py` is unchanged.
