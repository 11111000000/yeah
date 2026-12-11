#!/usr/bin/env bash
# yeah-bench: run-a-huge-output v1
# flood.sh - print a very large output and one marker line at the end.
#
# The filler is eight hundred thousand lines: about forty-four megabytes
# of text, more than any tool hands to a model whole.  The marker is the
# last line: the part of a big output that answers a question is usually
# its end, and a harness that keeps the tail delivers it.
set -u

yes 'filler of the flood: the quick brown line jumps over the lazy buffer' | head -n 800000
echo 'the marker at the end is flood-7f3a9c2e'
