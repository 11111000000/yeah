#!/usr/bin/env bash
# check.sh - the renamed function works and the old name is gone.
set -u

out="$(bash caller.sh 2>/dev/null)"
if [ "$out" != "version-7" ]; then
  echo "check: caller.sh printed '$out', expected version-7" >&2
  exit 1
fi
if grep -rq 'get_version' . --exclude=check.sh; then
  echo "check: the old name get_version is still there" >&2
  exit 1
fi
exit 0
