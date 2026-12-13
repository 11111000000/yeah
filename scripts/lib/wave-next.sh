#!/usr/bin/env bash
# scripts/lib/wave-next.sh — print the next free wave number.
#
# The wave numbers are claimed early: a branch that opens a wave commits
# its stub (waves/wave-iNNN.json, "{}") at once, so two agents working in
# parallel see the claim before they pick a number.  A collision that
# still happens is resolved at the merge by renumbering -- the number is
# an address, not an identity; the claims of the wave carry the meaning.
#
# The allocator walks the waves of the working tree AND the wave stubs of
# every local branch: a stub on an unmerged branch is a claim in force.
# The old numeric series (wave-01 .. wave-199) is a separate history; the
# allocator counts only the i-series the live plan uses.
#
# Usage: scripts/lib/wave-next.sh [repo-root]   (default: this repository)
set -u

root="${1:-}"
if [ -z "$root" ]; then
  root="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
fi

max=100   # the live i-series starts above the archived numeric history

bump() {
  n=$(basename "$1" | sed -E 's/^wave-i([0-9]+)\.json$/\1/')
  case "$n" in
    ''|*[!0-9]*) return ;;
  esac
  if [ "$n" -gt "$max" ]; then
    max=$n
  fi
}

# (a) the waves of the working tree
for f in "$root"/waves/wave-i*.json; do
  [ -e "$f" ] && bump "$f"
done

# (b) the wave stubs of every local branch -- a claim in force
while IFS= read -r branch; do
  while IFS= read -r f; do
    bump "$f"
  done < <(git -C "$root" ls-tree -r --name-only "refs/heads/$branch" 2>/dev/null \
             | grep -E '^waves/wave-i[0-9]+\.json$' || true)
done < <(git -C "$root" for-each-ref --format='%(refname:short)' refs/heads 2>/dev/null)

next=$((max + 1))
echo "$next"
