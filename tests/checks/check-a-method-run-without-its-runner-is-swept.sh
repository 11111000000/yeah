#!/usr/bin/env bash
# check-a-method-run-without-its-runner-is-swept.sh -- a method run that
# outlived its runner does not hold the root forever, and the run of a
# live runner is not touched.
#
# The scene is real processes, not a fake tree of /proc: a method run is
# started by hand against a root of its own -- a command line that names
# the method, the word `run', and the root -- and no runner stands above
# it.  The next runner of that root sweeps it (scripts/lib/tree.sh).  A
# second method run against the same root descends from a live pilot,
# and the sweep leaves it alone.  The check answers 0 when the orphan is
# gone and the run of the pilot is alive, and 1 when either of the two
# is not so.

set -u

script_dir="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$script_dir/../.." && pwd)"
# shellcheck source=scripts/lib/tree.sh
. "$repo/scripts/lib/tree.sh"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/yeah-sweep-check-XXXXXX")"
run_root="$tmp/root"
mkdir -p "$run_root"

orphan_pid=""
pilot_pid=""
owned_pid=""

cleanup() {
  [ -n "$orphan_pid" ] && kill -KILL "$orphan_pid" 2>/dev/null
  [ -n "$pilot_pid" ] && stop_tree "$pilot_pid" KILL
  [ -n "$owned_pid" ] && kill -KILL "$owned_pid" 2>/dev/null
  rm -rf "$tmp"
}
trap cleanup EXIT

# The orphan: a run of the method started by hand.  The words of the
# command line name the method, the root, and the run.
bash -c 'while :; do sleep 60; done' mathc --root "$run_root" run &
orphan_pid=$!

# The run of a live pilot: the pilot is the parent of the run, and the
# run names itself in a file, so the check can ask for it by pid.
cat > "$tmp/inner.sh" <<INNER
echo \$\$ > "$tmp/owned.pid"
while :; do sleep 60; done
INNER
cat > "$tmp/pilot.sh" <<OUTER
bash "$tmp/inner.sh" mathc --root "$run_root" run &
wait 2>/dev/null
OUTER
bash "$tmp/pilot.sh" live-pilot &
pilot_pid=$!

# the run of the pilot must exist before the sweep reads the tree
for _ in 1 2 3 4 5 6 7 8 9 10; do
  [ -f "$tmp/owned.pid" ] && break
  sleep 0.2
done
if [ ! -f "$tmp/owned.pid" ]; then
  echo "sweep-check: the run of the pilot never started" >&2
  exit 1
fi
owned_pid="$(cat "$tmp/owned.pid")"

sweep_orphan_method_runs "$run_root" TERM

# the orphan: gone within five seconds of the sweep
orphan_gone=0
for _ in 1 2 3 4 5 6 7 8 9 10; do
  if ! kill -0 "$orphan_pid" 2>/dev/null; then
    orphan_gone=1
    break
  fi
  sleep 0.5
done
if [ "$orphan_gone" -ne 1 ]; then
  echo "sweep-check: the method run without a runner is alive after the sweep (pid $orphan_pid)" >&2
  exit 1
fi

# the run of the pilot: alive after the sweep
if ! kill -0 "$owned_pid" 2>/dev/null; then
  echo "sweep-check: the sweep stopped the run of a live pilot (pid $owned_pid)" >&2
  exit 1
fi

echo "sweep-check: the orphan was swept and the run of the live pilot was left alone"
wait "$orphan_pid" 2>/dev/null
exit 0
