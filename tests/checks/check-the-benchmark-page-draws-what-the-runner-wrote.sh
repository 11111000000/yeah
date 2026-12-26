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
#      static picture the page carries no run id, no count of passed
#      tasks and no mark of a chart;
#   3. the history draws one mark per run and harness, hollow for an
#      aggregate whose records were not kept, and carries its numbers;
#   4. the criteria are scaled against the better side, and a side
#      without a journal is said, not drawn;
#   5. the race places every task on the line of time, says when a run
#      kept no instant, and a failure wears its colour over its harness;
#   6. a verdict is drawn only where the owner declared a floor;
#   7. the journal of Yeah and the journal a harness prints fold into
#      the same steps: the tools, the permissions, the usage of each
#      request, the notices between them; the reasoning folds shut, a
#      long result folds, and a script inside a tool result stays text;
#   8. the colour of code is the font-lock of the frame, and the markup
#      stays text;
#   9. the matrix opens a journal where there is one and only there;
#  10. every figure says what it is and carries its numbers as a table;
#  11. the published data draws end to end, and what the page says is
#      what the index says.
#
# The control of the claim turns every step of a journal into a notice:
# the journals fold into nothing, and the promises 7 and 11 fail.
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
