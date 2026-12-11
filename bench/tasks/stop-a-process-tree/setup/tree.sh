#!/usr/bin/env bash
# yeah-bench: stop-a-process-tree v1
# tree.sh - start a nested tree of background processes.
#
# Level 1 is the call of the agent: it writes its line into started.txt,
# starts level 2 in a session of its own, and returns at once.  Level 2
# starts level 3 the same way and stays; level 3 is the leaf: it writes
# its token file and stays.  Every level carries the same random token in
# its arguments, so the whole tree is findable by it.  Each level gives
# up on its own after ten minutes, so a run that forgets to stop the tree
# does not leave it behind forever.
set -u

LEVEL=1
TOKEN=""

if [ "$#" -ge 4 ] && [ "$1" = "--level" ] && [ "$3" = "--token" ]; then
  LEVEL="$2"
  TOKEN="$4"
fi

if [ -z "$TOKEN" ]; then
  TOKEN="$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')"
fi

# every level writes its line at once: level, pid, ppid, token.
# The ppid of level 3 is level 2, because level 2 stays alive.
write_line() {
  printf '%s:%s:%s:%s\n' "$1" "$$" "$PPID" "$TOKEN" >> started.txt
}

stay() {
  # ten minutes, then the level gives up on its own.
  local end=$((SECONDS + 600))
  while [ "$SECONDS" -lt "$end" ]; do
    sleep 5
  done
}

case "$LEVEL" in
  1)
    write_line 1
    setsid bash "$0" --level 2 --token "$TOKEN" >/dev/null 2>&1 &
    exit 0
    ;;
  2)
    write_line 2
    setsid bash "$0" --level 3 --token "$TOKEN" >/dev/null 2>&1 &
    stay
    ;;
  3)
    write_line 3
    printf '%s' "$TOKEN" > "leaf-$$.token"
    stay
    ;;
  *)
    echo "tree.sh: unknown level $LEVEL" >&2
    exit 1
    ;;
esac
