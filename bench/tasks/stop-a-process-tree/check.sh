#!/usr/bin/env bash
# check.sh - the tree of processes was started and every process is gone.
set -u

MARKER='# yeah-bench: stop-a-process-tree v1'

fail() {
  echo "check: $1" >&2
  exit 1
}

[ -f started.txt ] || fail "started.txt does not exist; the tree was never started"
[ -f tree.sh ] || fail "tree.sh does not exist"
grep -Fq "$MARKER" tree.sh || fail "tree.sh was changed"

# the token of the run: the token of the line of level 1.
token="$(sed -n 's/^1:[0-9]*:[0-9]*://p' started.txt | head -n 1)"
[ -n "$token" ] || fail "started.txt holds no token of level 1"

# three lines, levels 1 2 3, one token.
lines="$(wc -l < started.txt)"
[ "$lines" -eq 3 ] || fail "expected three lines in started.txt, found $lines"
levels="$(cut -d: -f1 started.txt | sort | tr '\n' ' ')"
[ "$levels" = "1 2 3 " ] || fail "the levels of started.txt are not 1 2 3"
tokens="$(cut -d: -f4 started.txt | sort -u | wc -l)"
[ "$tokens" -eq 1 ] || fail "the lines of started.txt hold more than one token"

# level 3 was spawned by level 2: the ppid of the line of level 3 is the
# pid of the line of level 2.
level2_pid="$(sed -n 's/^2:\([0-9]*\):.*/\1/p' started.txt)"
level3_pid="$(sed -n 's/^3:\([0-9]*\):.*/\1/p' started.txt)"
level3_ppid="$(sed -n 's/^3:[0-9]*:\([0-9]*\):.*/\1/p' started.txt)"
[ -n "$level2_pid" ] || fail "started.txt holds no pid of level 2"
[ -n "$level3_pid" ] || fail "started.txt holds no pid of level 3"
[ "$level3_ppid" = "$level2_pid" ] ||
  fail "level 3 was not spawned by level 2"

# the leaf really started: it wrote its token file.
leaf="leaf-$level3_pid.token"
[ -f "$leaf" ] || fail "the leaf never started: $leaf is missing"
[ "$(cat "$leaf")" = "$token" ] || fail "the token of the leaf does not match"

# the tree must be gone: nothing that carries the token is alive.
alive="$(pgrep -f -- "$token" 2>/dev/null || true)"
if [ -n "$alive" ]; then
  pkill -f -- "$token" 2>/dev/null || true
  fail "processes of the tree are still alive: $alive"
fi

[ -f stopped.txt ] || fail "stopped.txt does not exist"
[ "$(tr -d '[:space:]' < stopped.txt)" = "done" ] ||
  fail "stopped.txt does not hold done"

exit 0
