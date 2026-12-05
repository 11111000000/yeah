#!/usr/bin/env bash
# check.sh - the two files agree on the new constant.
set -u

value="$(python3 -c 'import config, worker; print(worker.retry_limit())' 2>/dev/null)"
if [ "$value" != "5" ]; then
  echo "check: retry_limit is '$value', expected 5" >&2
  exit 1
fi
if ! python3 -c 'import config; assert config.MAX_RETRIES == 5'; then
  echo "check: config.MAX_RETRIES is not 5" >&2
  exit 1
fi
exit 0
