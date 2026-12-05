# Rename a function everywhere it lives

**Kind:** multi-file-refactor

## Prompt

```text
The task workspace is %workspace%. Rename the shell function `get_version` to `print_version` in `lib.sh` and in every caller in `caller.sh`. After the rename, `bash caller.sh` must print `version-7`.
```

## Done means

- `bash caller.sh` prints `version-7`.
- The name `get_version` appears in no file of the workspace.
