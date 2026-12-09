#!/usr/bin/env bash
# scripts/lib/tree.sh — the tree of processes, and the way to stop it.
#
# This file is read, not run: the scripts that own a tree of processes
# (scripts/dev-timeout, scripts/live-pilot, scripts/gate) read it and
# call its functions.  The knowledge of /proc lives here, once: a copy
# of it in three scripts is three copies that drift apart, and the copy
# that drifts is the one that leaves a server behind.
#
# The functions:
#   now_ms                — the time in milliseconds
#   process_group PID     — the group of the process PID, or nothing
#   descendants PID       — the descendants of PID, the deepest first
#   kill_group PID SIGNAL — the signal to the group of PID
#   stop_tree PID SIGNAL  — the signal to the process and to its tree
#   stop_now PID          — the signal a timer sends: SIGTERM
#   own_group             — the group of this shell; it is never signalled
#
# The group of this shell is remembered once, when this file is read.
# The group of the shell that reads the file is never signalled: a
# mistake here would kill the gate that runs the check.
#
# The root of the tree of the processes is /proc.  The variable
# PROC_ROOT names another root: a check hands the scan a tree of fake
# stat files and reads the processes of it, and not the processes of the
# host.  The variable is read at every call and not once at the reading
# of this file.
#
# The scan of the tree does not stop at a stat file that is gone.  A
# process that exits while the tree is read is not a reason to leave the
# rest of the tree unread: the rest of the tree is what holds the
# children that are still alive, and a scan that stops there stops the
# stop of a tree in the middle and leaves a server behind.  A stat file
# that is there and cannot be read is another thing: the name of the
# file is said, because the reader does not know and says so.

now_ms() {
  printf '%s' "$(( $(date +%s%N) / 1000000 ))"
}

# The stat file of the process PID, read into stat_line.
#
# The answer is 0 when the line was read, 1 when the file cannot be
# reached at all (the process is gone: there is nothing to say about
# it), and 2 when the file is there and cannot be read (the reader does
# not know, and it says so).
stat_line=""
stat_file=""
read_stat() {
  local pid="$1"
  stat_file="${PROC_ROOT:-/proc}/$pid/stat"
  stat_line=""
  IFS= read -r stat_line 2>/dev/null < "$stat_file" || true
  if [ -n "$stat_line" ]; then
    return 0
  fi
  # The line could not be read.  A file that cannot be reached at all is
  # a process that is gone: there is nothing to say about it.  A file
  # that is there and holds no line is another thing: the name of the
  # file is said, because the reader does not know and says so.
  if [ -e "$stat_file" ]; then
    echo "tree: the stat file of a process cannot be read: $stat_file" >&2
    return 2
  fi
  return 1
}

# The parent and the group of the process of the stat line LINE.
#
# The name of a process may hold spaces and parentheses of its own, so
# the fields of the stat line are read after the LAST closing
# parenthesis: what is left is the state, the parent, the group, the
# session, and the rest.
#
# The answer is in stat_parent and stat_group, and the function fails
# when the line is not a stat line.
stat_parent=""
stat_group=""
stat_fields_of() {
  local line="$1" words
  stat_parent=""
  stat_group=""
  case "$line" in
    *") "*) words="${line##*) }" ;;
    *) return 1 ;;
  esac
  # the words after the name: the state, the parent, the group, the
  # session, and the rest
  case "$words" in
    *" "*) words="${words#* }" ;;
    *) return 1 ;;
  esac
  case "$words" in
    *" "*) stat_parent="${words%% *}"; words="${words#* }" ;;
    *) return 1 ;;
  esac
  case "$words" in
    *" "*) stat_group="${words%% *}" ;;
    *) stat_group="$words" ;;
  esac
  [ -n "$stat_parent" ] && [ -n "$stat_group" ]
}

# The process group of the process PID, or nothing when the process is
# gone.
process_group() {
  read_stat "$1" || return 0
  stat_fields_of "$stat_line" || return 0
  printf '%s\n' "$stat_group"
}

# The tree of the processes, read once.
#
# The pids of the tree are in tree_order, in the order of the reading,
# and the children of every parent of the tree are in tree_children, in
# the order of the reading too.
#
# The scan reads the stat file of every process of the tree and it goes
# on at a file that is gone: the process exited while the tree was read
# and the children that are still alive are in the rest of the tree.
# The scan reads the tree once and not once per level of it: a scan per
# level reads the tree of the host as many times as the tree is deep,
# and the depth is not known.
declare -a tree_order=()
declare -A tree_children=()

scan_tree() {
  local root file pid
  root="${PROC_ROOT:-/proc}"
  tree_order=()
  tree_children=()
  for file in "$root"/[0-9]*/stat; do
    pid="${file%/*}"
    pid="${pid##*/}"
    case "$pid" in
      ''|*[!0-9]*) continue ;;
    esac
    read_stat "$pid" || continue
    if ! stat_fields_of "$stat_line"; then
      echo "tree: the stat file of a process holds no stat line: $stat_file" >&2
      continue
    fi
    case "$stat_parent" in
      ''|*[!0-9]*) continue ;;
    esac
    tree_order+=("$pid")
    tree_children["$stat_parent"]="${tree_children[$stat_parent]:-} $pid"
  done
}

# The descendants of the process PID in the tree that was read, the
# deepest first.
#
# The walk has a limit of the depth: a tree that holds a cycle does not
# make the walk endless.
descendants_of() {
  local parent="$1" depth="${2:-0}" child
  [ "$depth" -lt 64 ] || return 0
  # The children of the parent are the words of the list of them, and
  # the pids of the tree are numbers: the list is split into words and
  # not into names.
  for child in ${tree_children[$parent]:-}; do
    descendants_of "$child" "$((depth + 1))"
    printf '%s\n' "$child"
  done
}

# The descendants of PID, the deepest first.
descendants() {
  local parent="$1"
  case "$parent" in
    ''|*[!0-9]*) return 0 ;;
  esac
  scan_tree
  descendants_of "$parent"
}

own_group="$(process_group $$)"

# Signal the group of PID, but only when PID leads a group of its own.
# The group of this shell is never signalled: a mistake here would kill
# the gate that runs the check.
kill_group() {
  local pid="$1" signal="$2" group
  group="$(process_group "$pid")"
  if [ -n "$group" ] && [ "$group" = "$pid" ] && [ "$group" != "$own_group" ]; then
    kill -"$signal" "-$group" 2>/dev/null || true
  fi
}

# Stop the process PID and everything it started.
stop_tree() {
  local pid="$1" signal="$2" child
  for child in $(descendants "$pid"); do
    kill_group "$child" "$signal"
    kill -"$signal" "$child" 2>/dev/null || true
  done
  kill_group "$pid" "$signal"
  kill -"$signal" "$pid" 2>/dev/null || true
}

# Stop the process PID the way a timer stops it.
stop_now() {
  stop_tree "$1" TERM
}

# The orphaned runs of the method: a run of the method of a root whose
# runner is gone.
#
# A runner holds the lock of the root, starts the method, and stops it
# when the run ends.  A method run that outlived its runner holds the
# lock of a dead man: no limit bounds it, nobody stops it, and nobody
# will ever read its verdict.  The next runner of the same root sweeps
# it before it waits for the lock.  The runner of a run is the parent
# of the run: a runner holds the lock of the root and starts the
# method as its own child, and a method run whose parent names no
# runner is a run of nobody, whatever lives above the parent.
#
# The runners are named by the words of their own command lines: the
# pilot (`live-pilot'), the runner of the development loop
# (`scripts/dev'), and the gate (`scripts/gate').  A method run
# started by hand belongs to nobody, and a run that belongs to nobody
# is swept -- the run of the method is waited for, not watched, and a
# run that nobody waits for is a corpse in the making.
#
# The candidates are the processes whose command line names the method
# (a word whose basename begins with `mathc' -- the binary, the
# executable of the build, the wrapper), runs the method (the word
# `run' among the words) and names this root: the word after `--root',
# resolved against the cwd of the process when it is relative, or the
# cwd of the process itself when no `--root' is named.  PROC_ROOT
# names a tree of fake processes for a check; a fake tree carries no
# cwd, and a candidate that names no `--root' in a fake tree cannot be
# placed and is left alone.
#
# The stop is the one stop of this file: the sweep calls stop_tree and
# keeps no second way to stop a tree.
sweep_orphan_method_runs() {
  local root="$1" signal="${2:-TERM}"
  local proc="${PROC_ROOT:-/proc}"
  local real_root file pid word cmdline parent cand_root cwd
  local -a args
  local is_method is_run next_is_root owned
  real_root="$(realpath -m -- "$root" 2>/dev/null || printf '%s' "$root")"
  for file in "$proc"/[0-9]*/cmdline; do
    pid="${file%/*}"
    pid="${pid##*/}"
    case "$pid" in
      ''|*[!0-9]*) continue ;;
    esac
    [ "$pid" = "$$" ] && continue
    # the words of the command line; a process that is gone while it
    # is read is left alone, and the stderr of the redirection is
    # silenced first: a candidate that is gone is a quiet miss, not a
    # cry of the scan
    mapfile -d '' -t args 2>/dev/null < "$file" || continue
    [ "${#args[@]}" -gt 0 ] || continue
    # the method: a word whose basename begins with `mathc'
    is_method=0
    for word in "${args[@]}"; do
      case "${word##*/}" in
        mathc*) is_method=1; break ;;
      esac
    done
    [ "$is_method" -eq 1 ] || continue
    # the run: the word `run' among the words
    is_run=0
    for word in "${args[@]}"; do
      if [ "$word" = "run" ]; then is_run=1; break; fi
    done
    [ "$is_run" -eq 1 ] || continue
    # the root of the candidate: the word after `--root', or the cwd
    # of the process
    cand_root=""
    next_is_root=0
    for word in "${args[@]}"; do
      if [ "$next_is_root" -eq 1 ]; then
        cand_root="$word"
        break
      fi
      case "$word" in
        --root) next_is_root=1 ;;
        --root=*) cand_root="${word#--root=}" ;;
      esac
    done
    if [ -n "$cand_root" ]; then
      case "$cand_root" in
        /*) ;;
        *)
          cwd="$(readlink "$proc/$pid/cwd" 2>/dev/null)" || continue
          cand_root="$cwd/$cand_root"
          ;;
      esac
    else
      cand_root="$(readlink "$proc/$pid/cwd" 2>/dev/null)" || continue
    fi
    cand_root="$(realpath -m -- "$cand_root" 2>/dev/null)" || continue
    [ "$cand_root" = "$real_root" ] || continue
    # the runner: the parent of the run.  A walk up the whole ancestry
    # would call every process of a gate a child of the gate's pilot
    # -- including the orphans a check of the gate builds for its own
    # scene -- and the sweep would spare the corpses it exists to
    # sweep.  One hop is the truth of it: the runner that starts a
    # method run is the process the method run was born to.
    owned=0
    parent="$pid"
    if read_stat "$parent" && stat_fields_of "$stat_line"; then
      parent="$stat_parent"
      if [ "$parent" != "0" ] && [ "$parent" != "$pid" ]; then
        cmdline="$(tr '\0' ' ' 2>/dev/null < "$proc/$parent/cmdline")" || cmdline=""
        case "$cmdline" in
          *live-pilot*|*"scripts/dev run"*|*scripts/gate*)
            owned=1
            ;;
        esac
      fi
    fi
    [ "$owned" -eq 1 ] && continue
    echo "tree: the method run $pid of $real_root has no live runner and is swept" >&2
    stop_tree "$pid" "$signal"
  done
}
