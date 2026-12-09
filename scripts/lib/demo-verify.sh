#!/usr/bin/env bash
# The one verification that a demo drives the Emacs it started.
#
# `scripts/demo-session-screenshots.sh` sources this file and calls
# `demo-verify` with the state its Emacs wrote; the canary of the claim
# calls it directly with hostile fixtures, so the refusals below are
# proven to bite and not merely read well.
#
# Usage: demo-verify STATE EXPECTED_PID LIB_PREFIX
#
# STATE is a file of three tab-separated fields, written by the Emacs the
# script started: the path of the loaded `yeah-journal', whether the
# clock function of the current kernel exists, and the pid of the Emacs
# that answered.  The script started one Emacs with its own lib on the
# load path; anything else that answers the server is a demonstration of
# the kernel of another day, and the frames of another day are exactly
# what the site must not show.
#
# Exit codes: 0 -- the driven Emacs is the one the script started; 2 --
# refusal, the cause is printed.

demo-verify() {
  local state="$1" expected_pid="$2" lib_prefix="$3"
  if [ ! -s "$state" ]; then
    echo "the demo emacs answered nothing the verifier can read: $state is missing"
    return 2
  fi
  local lib clock pid
  IFS=$'\t' read -r lib clock pid < "$state"
  if [ "$pid" != "$expected_pid" ]; then
    echo "the server answered another emacs: pid $pid, the script started $expected_pid"
    return 2
  fi
  case "$lib" in
    "$lib_prefix"/*) ;;
    *) echo "the demo emacs loads the journal from $lib, not from $lib_prefix"
       return 2 ;;
  esac
  if [ "$clock" != "t" ]; then
    echo "the demo emacs runs an older kernel: yeah-journal--clock is missing"
    return 2
  fi
  return 0
}
