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
base="$(git -C "$root" symbolic-ref --short HEAD 2>/dev/null || echo master)"
git -C "$root" init -q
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

rm -rf "$root"

if [ -n "$failures" ]; then
  echo "wave-allocator: $failures"
  exit 1
fi
exit 0
