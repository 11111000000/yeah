#!/usr/bin/env bash
# tool.sh - count to a limit, verbosely or not.
count=3
verbose=0
while getopts "n:v" opt; do
  case "$opt" in
    n) count="$OPTARG" ;;
    v) verbose=1 ;;
    *) echo "usage: tool.sh [-n count] [-v]" >&2; exit 2 ;;
  esac
done
for i in $(seq 1 "$count"); do
  if [ "$verbose" = "1" ]; then
    echo "count $i of $count"
  else
    echo "$i"
  fi
done
