#!/usr/bin/env bash
# tests/checks/check-the-benchmark-page-draws-what-the-runner-wrote.sh
#
# The page of the benchmark draws what the runner wrote.
#
# Copyright (C) 2026  Petr Kosov
#
# This file is part of Yeah.
#
# Yeah is free software: you can redistribute it and/or modify
# it under the terms of the Apache License, Version 2.0.
#
# The page is site/benchmark/index.html and its script is
# site/benchmark/bench.js.  Until wave i249 the page was methodology
# with a table: seven windows of prose, three tables typed by hand --
# the pilot, the history, twenty-seven titles -- a chart of six bars
# whose widths were typed too, and a journal shown as raw JSON, one card
# per record.  Nothing checked that a number on the page was a number
# the runner wrote.
#
# The first part of the script is pure -- functions from data to
# strings -- and tests/support/yeah-benchmark-page.mjs holds those
# functions to what they say, under Node:
#
#   1. the page is the frame: seven windows, a tab and a Buffers entry
#      for each, the script loaded once;
#   2. no number of a run is typed into the page by hand: outside the
#      static picture and the window of the method the page carries no
#      run id, no count of passed tasks, no date and no mark of a chart,
#      and it names no provider the project left;
#   3. the script parses without the page and exports its functions;
#   4. the comparison is a match-up: the latest full run of each harness
#      on one task set and one model, and a run Yeah made alone keeps
#      the competitor of its own latest run and says that the two ran
#      apart;
#   5. the measures stand side by side with their numbers: the better
#      side ticked, a tie unticked, a side without a journal named;
#   6. under every bar stands the spread of the same harness over its
#      full runs on the set, and a lead holds only where every run of
#      the one beat every run of the other;
#   7. the categories are counted per harness, and a full circle is not
#      drawn;
#   8. task by task: the gap says who was faster, and the chart says how
#      many;
#   9. the race places every task on the line of time, lane by run, every
#      lane from its own start; it says when a run kept no instant, and a
#      failure wears its colour over its harness;
#  10. a verdict is drawn only where the owner declared a floor, and a
#      match-up says when it was measured;
#  11. the standing set has its table, one row per full run, and the rest
#      of the history is folded, a provider the owner left marked as left;
#  12. the cost is a dot per task in the lane of its harness, with the
#      median of the lane through its dots;
#  13. the journal of Yeah folds into steps: the tools, the permissions,
#      the usage of each request, the notices between them;
#  14. the journal a harness prints folds into the same steps; in both the
#      reasoning folds shut, a long result folds, and a script inside a
#      tool result stays text;
#  15. the colour of code is the font-lock of the frame, and the markup
#      stays text;
#  16. the matrix opens a journal where there is one and only there, and
#      a spot run is no column;
#  17. every figure says what it is and carries its numbers as a table;
#  18. the published data draws end to end, and the page types nothing it
#      did not read;
#  19. the page boots on the published data, under a window of its own,
#      and draws the comparison in every window.
#
# The control of the claim has two halves.  The first turns every step of
# a journal into a notice: the journals fold into nothing, and the
# promises 13, 14 and 19 fail.  The second looks for the competitor in
# the run of Yeah alone: the comparison loses the side that ran on
# another day, and the promises 4, 6, 10, 11, 18 and 19 fail.
#
# No network is touched and no model is called.
#
# Exit codes: 0 -- the page draws what the runner wrote; 1 -- it does
# not; 2 -- node is not on PATH.

set -u

root="$(cd "$(dirname "$0")/../.." && pwd)"
name="bench-page"

if ! command -v node >/dev/null 2>&1; then
  echo "$name: node is not on PATH" >&2
  exit 2
fi

output="$(mktemp "${TMPDIR:-/tmp}/yeah-bench-page-XXXXXX" 2>/dev/null || true)"
if [ -z "$output" ]; then
  echo "$name: no place for the output of node" >&2
  exit 2
fi

# The file runs itself: node:test runs its tests when the file is run
# directly and answers 1 when one fails -- and says which, by name.
node "$root/tests/support/yeah-benchmark-page.mjs" > "$output" 2>&1
rc=$?

# the lines a reader of the check needs: what passed, what failed, and
# the words of each failure
grep -E '^ *(ok|not ok|# (tests|pass|fail))' "$output" | sed -e 's/^ *//' -e "s/^/$name: /"
if [ "$rc" -ne 0 ]; then
  awk '/^not ok/{show=1; next} /^# Subtest:|^ok /{show=0} show && /^ +[^ ]/ {print "'"$name"':  " $0}' "$output" | head -80
fi
rm -f "$output"
exit "$rc"
