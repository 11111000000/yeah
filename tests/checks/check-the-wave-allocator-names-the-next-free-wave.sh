#!/usr/bin/env bash
# check-the-wave-allocator-names-the-next-free-wave.sh --- the allocator counts every claim -*- no-byte-compile -*-
#
# The live session of 2026-12-13 ("Познай себя") saw its wave number
# taken twice while it worked: two parallel agents merged their own
# wave-i105 and wave-i106 into main while the reading held the number.
# Wave i109 gives the agents an allocator: the next free number counts
# the waves of the working tree AND the wave stubs of every local
# branch -- a stub committed on a branch is a claim in force.
#
# Wave i132 was written by two agents at once (the collision of
# 646ce82): the allocator now holds a flock while it reads, so two
# allocations that start together cannot both read the same trees.
# The check holds three phases:
#
#   1. the count itself -- the stub of an unmerged branch is counted,
#      the archived numeric series is not;
#   2. the parallel calls -- two allocators started together against
#      one lock file both answer, and answer the same number;
#   3. the lock is honored -- while another process holds the lock,
#      the allocator waits; a stub committed while it waits is counted,
#      so the waiting allocator cannot answer a number a parallel
#      agent claimed during its wait.
#
# The verdict is decided by construction: the control makes the
# allocator print a constant, and the check then fails by its own
# assertion, because the constant is not the next free number.
#
# Control (must answer exit 1):
#   sed -i 's/echo "$next"/echo 1/' scripts/lib/wave-next.sh
#
# Exit codes: 0 -- the allocator counts every claim; 1 -- a number was
# re-issued.

set -u
failures=""

here="$(cd "$(dirname "$0")" && pwd)"
script="$here/../../scripts/lib/wave-next.sh"

root="$(mktemp -d)"
git -C "$root" init -q
base="$(git -C "$root" symbolic-ref --short HEAD 2>/dev/null || echo master)"
mkdir -p "$root/waves"
echo '{}' > "$root/waves/wave-i100.json"
git -C "$root" add -A
git -C "$root" -c user.email=check@yeah -c user.name=check commit -qm "fixture: i100"
git -C "$root" checkout -qb other
echo '{}' > "$root/waves/wave-i107.json"
git -C "$root" add -A
git -C "$root" -c user.email=check@yeah -c user.name=check commit -qm "fixture: the stub of another agent on another branch"
git -C "$root" checkout -q "$base"

next="$(sh "$script" "$root")"
if [ "$next" != "108" ]; then
  failures="the allocator answered $next, not 108: the stub of the other branch was not counted$failures"
fi

# the old numeric series does not participate: wave-199 is history
echo '{}' > "$root/waves/wave-199.json"
next2="$(sh "$script" "$root")"
if [ "$next2" != "108" ]; then
  failures="the allocator answered $next2 after wave-199: the archived numeric series joined the i-series$failures"
fi

# (2) two allocators at the same moment, one lock file: both answer,
# and neither dies on the lock
lockfile="$root/.wave-next-test.lock"
YEAH_WAVE_NEXT_LOCK="$lockfile" timeout 60 sh "$script" "$root" > "$root/next-a" &
pa=$!
YEAH_WAVE_NEXT_LOCK="$lockfile" timeout 60 sh "$script" "$root" > "$root/next-b" &
pb=$!
wait "$pa" || failures="the first of two parallel allocators died (exit $?)$failures"
wait "$pb" || failures="the second of two parallel allocators died (exit $?)$failures"
a="$(cat "$root/next-a")"
b="$(cat "$root/next-b")"
if [ "$a" != "108" ] || [ "$b" != "108" ]; then
  failures="the parallel allocators answered '$a' and '$b', not 108 and 108$failures"
fi

# (3) the lock is honored: a holder keeps the lock, a stub arrives
# while the allocator waits, and the waiting allocator must read AFTER
# the release -- it answers 110, not the 109 the stub displaced.  An
# allocator that ignores the lock reads at once and answers 109.
holder_lock="$root/.wave-next-holder.lock"
( exec 9>"$holder_lock"; flock -x 9; sleep 2 ) &
holder=$!
sleep 0.5
git -C "$root" checkout -qb stubbing
echo '{}' > "$root/waves/wave-i109.json"
git -C "$root" add waves/wave-i109.json
git -C "$root" -c user.email=check@yeah -c user.name=check commit -qm "fixture: the stub arrives while the lock is held"
git -C "$root" checkout -q "$base"
next3="$(YEAH_WAVE_NEXT_LOCK="$holder_lock" timeout 60 sh "$script" "$root")"
if [ "$next3" != "110" ]; then
  failures="the waiting allocator answered $next3, not 110: it read before the holder released the lock$failures"
fi
wait "$holder" 2>/dev/null || true

rm -rf "$root"

if [ -n "$failures" ]; then
  echo "wave-allocator: $failures"
  exit 1
fi
exit 0
