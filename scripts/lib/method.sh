#!/usr/bin/env bash
# scripts/lib/method.sh — the place of the method.
#
# This file is read, not run: the scripts that call the method read it and
# call its function.  The method is one binary, and the way to find it is
# one thing: a copy of the search in two scripts is two copies that drift
# apart, and the copy that drifts is the one that runs the gate of the
# project with no method at all.
#
# The functions:
#   find_mathc — the path of the method binary, or nothing when there is
#                none.  MATHC names it; else it is `mathc' on PATH; else
#                the binary of the user in ~/.local/bin.

# The knowledge of /proc and of the tree of processes lives in one
# place, and the sweep of the orphaned runs of the method reads that
# place: a sweep that carried its own scan would be a second scan.
# shellcheck source=scripts/lib/tree.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/tree.sh"

find_mathc() {
  if [ -n "${MATHC:-}" ]; then
    printf '%s' "${MATHC}"
    return 0
  fi
  if command -v mathc >/dev/null 2>&1; then
    command -v mathc
    return 0
  fi
  if [ -x "$HOME/.local/bin/mathc" ]; then
    printf '%s' "$HOME/.local/bin/mathc"
    return 0
  fi
  return 1
}

# The root of the repository that reads this file.  The lock of the run
# belongs to the root, whatever the working directory of the caller is.
_method_root="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/../.." && pwd)"

# One run of the method at a time.  Two runs copy the tree in parallel
# and the copies collide: the red map of 2026-12-03 and the race of
# 2026-12-08 (a changed gate that ran beside a full gate) were both two
# runs sharing one root.  The lock is an open file description of the
# root, so a run that is killed releases it with its descriptors and
# the next run does not inherit a dead man's lock.  A second run waits,
# and the wait is bounded -- YEAH_LOCK_WAIT, the limit of the gate when
# the gate names one, 1800 s otherwise: a runner that arrived second
# answers 3 (unknown) when the lock is not given in time, and unknown
# is not pass.  Before the wait the runner sweeps the method runs of
# the root that outlived their runners: the lock of a dead man is held
# with no limit and no stopper, and the sweep is the one stop of
# tree.sh.
method_exclusive() {
  (
    sweep_orphan_method_runs "$_method_root"
    mkdir -p "$_method_root/.math"
    exec 9>>"$_method_root/.math/run.lock"
    if ! flock -w "${YEAH_LOCK_WAIT:-1800}" 9; then
      echo "method: the lock of $_method_root was not given within ${YEAH_LOCK_WAIT:-1800}s" >&2
      exit 3
    fi
    exec "$@"
  )
}
