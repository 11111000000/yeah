#!/usr/bin/env bash
# scripts/lib/wave-next.sh — print the next free wave number.
#
# The wave numbers are claimed early: a branch that opens a wave commits
# its stub (waves/wave-iNNN.json, "{}") at once, so two agents working in
# parallel see the claim before they pick a number.  A collision that
# still happens is resolved at the merge by renumbering -- the number is
# an address, not an identity; the claims of the waves carry the meaning.
#
# Two collisions of 2027-01-01 were claims the first scans cannot see:
# the changelog of v0.24.0 said "Waves i313-i326" with no wave file
# anywhere (the allocator answered 326), and a worktree that had branched
# before i332 landed on main answered with i332 still free.  The
# allocator now walks five sources, and the answer carries its sources:
# one line per claimed number and where it was seen on stderr, the free
# number alone on stdout -- a command substitution keeps working, and a
# reader sees why, not only what.
#
#   (a) the waves of the working tree
#   (b) the wave stubs of every local branch -- a stub on an unmerged
#       branch is a claim in force
#   (c) the waves of origin/main as this clone knows it -- a branch
#       that was pushed and deleted keeps its claim in the origin's tree
#   (d) the waves of the main working tree -- the freshest claims land
#       there first, and a stale worktree cannot see them otherwise
#   (e) the numbers CHANGELOG.md claims -- "wave iN" claims one number,
#       "waves iX-iY" claims every number of the range
#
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

declare -A claim=()

num_of() {
  basename "$1" | sed -E 's/^wave-i([0-9]+)\.json$/\1/'
}

# claim_from N LABEL -- record the number N as claimed, with where it
# was seen; a number seen in two places names both.
claim_from() {
  local n="$1" prev
  case "$n" in
    ''|*[!0-9]*) return ;;
  esac
  if [ "$n" -gt "$max" ]; then
    max=$n
  fi
  prev="${claim[$n]:-}"
  case "|$prev|" in
    *"|$2|"*) return ;;
  esac
  claim[$n]="$prev|$2|"
}

# (a) the waves of the working tree
for f in "$root"/waves/wave-i*.json; do
  [ -e "$f" ] && claim_from "$(num_of "$f")" "the working tree"
done

# (b) the wave stubs of every local branch -- a claim in force
while IFS= read -r branch; do
  while IFS= read -r f; do
    claim_from "$(num_of "$f")" "branch $branch"
  done < <(git -C "$root" ls-tree -r --name-only "refs/heads/$branch" 2>/dev/null \
             | grep -E '^waves/wave-i[0-9]+\.json$' || true)
done < <(git -C "$root" for-each-ref --format='%(refname:short)' refs/heads 2>/dev/null)

# >>> scan c: origin/main -- a branch that was pushed and deleted keeps its claim here
while IFS= read -r f; do
  claim_from "$(num_of "$f")" "origin/main"
done < <(git -C "$root" ls-tree -r --name-only origin/main -- waves/ 2>/dev/null \
           | grep -E '^waves/wave-i[0-9]+\.json$' || true)
# <<< scan c

# (d) the main working tree of the repository -- the first entry of the
# worktree list; the freshest local claims land there first
main_tree="$(git -C "$root" worktree list --porcelain 2>/dev/null \
  | while IFS= read -r line; do
      case "$line" in
        'worktree '*) printf '%s\n' "${line#worktree }"; break ;;
      esac
    done)"
if [ -n "$main_tree" ] && [ "$main_tree" != "$root" ] && [ -d "$main_tree/waves" ]; then
  main_label="the main worktree ($(printf '%s' "$main_tree" | tr -d '|'))"
  for f in "$main_tree"/waves/wave-i*.json; do
    [ -e "$f" ] && claim_from "$(num_of "$f")" "$main_label"
  done
fi

# >>> scan e: the changelog -- a mention is a claim, a range claims every number
changelog="$root/CHANGELOG.md"
if [ -f "$changelog" ]; then
  while IFS= read -r m; do
    [ -n "$m" ] || continue
    range_re='i([0-9]+)[[:space:]]*(-|–|—)[[:space:]]*i([0-9]+)$'
    if [[ "$m" =~ $range_re ]]; then
      lo="${BASH_REMATCH[1]}" hi="${BASH_REMATCH[3]}"
      if [ "$lo" -gt "$hi" ]; then
        t="$lo"; lo="$hi"; hi="$t"
      fi
      if [ $((hi - lo)) -gt 1000 ]; then
        # a range this wide is not a claim, it is noise: keep the ends
        claim_from "$lo" "CHANGELOG.md"
        claim_from "$hi" "CHANGELOG.md"
      else
        for ((n = lo; n <= hi; n++)); do
          claim_from "$n" "CHANGELOG.md"
        done
      fi
    else
      claim_from "${m//[!0-9]/}" "CHANGELOG.md"
    fi
  done < <(grep -oiE 'waves? i[0-9]+([[:space:]]*(-|–|—)[[:space:]]*i[0-9]+)?' "$changelog" 2>/dev/null || true)
fi
# <<< scan e

# the provenance: one line per claimed number and where it was seen
if [ "${#claim[@]}" -gt 0 ]; then
  for n in $(printf '%s\n' "${!claim[@]}" | sort -n); do
    labels="${claim[$n]}"
    labels="${labels#|}"; labels="${labels%|}"
    echo "i$n: ${labels//|/, }" >&2
  done
fi

next=$((max + 1))
echo "$next"
