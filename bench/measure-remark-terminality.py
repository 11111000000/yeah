#!/usr/bin/env python3
"""Measure the terminality of the delivered completed runs, two ways.

The instrument of the counting correction (2027-01-01, §7) of
docs/archive/REMARK-VS-ANSWER-STUDY-2026-12-31.md.  The study's §1
definition of terminal reads the journals literally: a run is terminal
when its last substantive word carries a record id greater than the id
of the last executed (ok: true) tool-end of the same run.  The
definition counts the finish/handoff CALL itself as the last tool --
and every kernel-delivered answer (the from-summary promotion, the
thinking delivery, the from-finish message) is written around the
finish settle, so its record id is smaller than the finish's own
tool-end id: a delivered answer is branded mid-road by construction.
This script prints the §1 count unchanged (so the correction stays
reproducible against the study) and, beside it, the same comparison
counted over the tool-ends of real work only -- tool-ends whose tool
is `finish' or `handoff' are excluded -- plus the delivered/silent
totals of the same universe.

The universe is the study's: the runs whose last `turn-end' record
says `completed'.  In this kernel that state is the marker of a run
that ended through the finish ladder (the study's §2 phrase
"completed with a finish"); a run handed to the next micro-run ends
`handed-off' and is a different class.  Because the phrase also reads
as an explicit-finish-record filter, the script re-counts the same
four numbers over the strict subset -- the completed runs that also
carry a `finish' tool-request or tool-end -- and prints it as a
second block, so both readings of the phrase are on the record.

The readers mirror the kernel on the tree the study measured
(docs/archive/REMARK-VS-ANSWER-STUDY-2026-12-31.md §1, tree 82f418f):

- the words of a run are the payloads of its `assistant-message'
  records without `progress', payload a string
  (`yeah-turn--delivered-words-of-run', lib/yeah-turn.el:2521);
- delivered means any word holds at least 32 characters
  (`yeah-turn-delivery-min-text-chars', lib/yeah-turn.el:436);
- the terminal state of a run lives on its last `turn-end' record
  (state, run_id, id), the field set of lib/yeah-events.el:51.

Deterministic: stdlib only, no network, no clock, no randomness; the
journals are walked in sorted path order and the records of a run in
record-id order.  One command re-measures everything the correction
quotes:

  python3 bench/measure-remark-terminality.py

An optional argument replaces the journal glob (default
~/.local/share/yeah/projects/*/sessions/*.jsonl).
"""

import glob
import json
import os
import sys

DELIVERED_MIN_CHARS = 32  # yeah-turn-delivery-min-text-chars
EXIT_TOOLS = frozenset(("finish", "handoff"))


class Run(object):
    """The records of one run, grouped the way the kernel's readers read them."""

    def __init__(self):
        self.words = []        # (id, payload) of substantive assistant-messages
        self.tool_ends = []    # (id, tool, ok) of tool-end records
        self.finish_asked = False
        self.end_state = None  # the state of the last turn-end record
        self.end_id = -1

    def word(self, rec_id, payload):
        if len(payload) >= DELIVERED_MIN_CHARS:
            self.words.append((rec_id, payload))

    def delivered(self):
        return bool(self.words)

    def last_word_id(self):
        return max(rec_id for rec_id, _ in self.words)

    def last_ok_tool_end(self, real_only):
        best = None
        for rec_id, tool, ok in self.tool_ends:
            if not ok:
                continue
            if real_only and tool in EXIT_TOOLS:
                continue
            if best is None or rec_id > best:
                best = rec_id
        return best

    def terminal(self, real_only):
        last_end = self.last_ok_tool_end(real_only)
        if last_end is None:
            # No executed tool of this class settled: every word sits
            # after the last tool, so the run is terminal by the
            # definition (option A refuses on no terminal-position
            # word, not on no tool).
            return True
        return self.last_word_id() > last_end


def walk(journals_glob):
    """Group the records of every journal by run_id.

    Returns (runs, file_count, parse_failures, non_object_records).
    A parse failure is a nonblank line json.loads refuses; a
    non-object record is a line that parses to something that is not
    a JSON object (the journals carry a few; they are skipped).
    """
    runs = {}
    file_count = 0
    parse_failures = 0
    non_object_records = 0
    for path in sorted(glob.glob(journals_glob)):
        file_count += 1
        try:
            handle = open(path, "r", encoding="utf-8", errors="replace")
        except OSError:
            continue
        with handle:
            for line in handle:
                line = line.strip()
                if not line:
                    continue
                try:
                    rec = json.loads(line)
                except ValueError:
                    parse_failures += 1
                    continue
                if not isinstance(rec, dict):
                    non_object_records += 1
                    continue
                run_id = rec.get("run_id")
                if not isinstance(run_id, str):
                    continue
                run = runs.get(run_id)
                if run is None:
                    run = runs[run_id] = Run()
                rec_type = rec.get("type")
                rec_id = rec.get("id")
                if rec_type == "assistant-message":
                    if rec.get("progress"):
                        continue
                    payload = rec.get("payload")
                    if not isinstance(payload, str):
                        continue
                    if isinstance(rec_id, int):
                        run.word(rec_id, payload)
                elif rec_type == "tool-end":
                    tool = rec.get("tool")
                    if isinstance(rec_id, int):
                        run.tool_ends.append(
                            (rec_id, tool, rec.get("ok") is True))
                    if tool == "finish":
                        run.finish_asked = True
                elif rec_type == "tool-request":
                    if rec.get("tool") == "finish":
                        run.finish_asked = True
                elif rec_type == "turn-end":
                    if isinstance(rec_id, int) and rec_id > run.end_id:
                        run.end_id = rec_id
                        run.end_state = rec.get("state")
    return runs, file_count, parse_failures, non_object_records


def terminality(delivered):
    """Return (literal terminal, literal mid-road, real terminal, real mid-road)."""
    lit_t = lit_r = real_t = real_r = 0
    for run in delivered:
        if run.terminal(False):
            lit_t += 1
        else:
            lit_r += 1
        if run.terminal(True):
            real_t += 1
        else:
            real_r += 1
    return lit_t, lit_r, real_t, real_r


def share(part, whole):
    if not whole:
        return "n/a"
    return "%d%%" % round(100.0 * part / whole)


def report_block(name, runs):
    delivered = [run for run in runs if run.delivered()]
    silent = len(runs) - len(delivered)
    lit_t, lit_r, real_t, real_r = terminality(delivered)
    print("%s: %d runs, %d delivered (>=%d chars), %d silent"
          % (name, len(runs), len(delivered), DELIVERED_MIN_CHARS, silent))
    print("  terminality, literal (every tool-end counts; the study's §1):"
          " terminal %d / mid-road %d (%s mid-road)"
          % (lit_t, lit_r, share(lit_r, len(delivered))))
    print("  terminality, real tools only (finish/handoff tool-ends excluded):"
          " terminal %d / mid-road %d (%s mid-road)"
          % (real_t, real_r, share(real_r, len(delivered))))
    print("  option A refusal estimate (silent + real-only mid-road):"
          " %d of %d completed runs (%s)"
          % (silent + real_r, len(runs), share(silent + real_r, len(runs))))


def main(argv):
    journals_glob = argv[1] if len(argv) > 1 else os.path.expanduser(
        "~/.local/share/yeah/projects/*/sessions/*.jsonl")
    runs, file_count, parse_failures, non_object = walk(journals_glob)

    completed = [run for run in runs.values() if run.end_state == "completed"]
    strict = [run for run in completed if run.finish_asked]

    print("universe: %d journal files, %d parse failures, %d non-object records,"
          % (file_count, parse_failures, non_object))
    print("          %d runs total" % len(runs))
    report_block("completed runs (turn-end state completed)", completed)
    print("strict subset -- completed runs that also carry a finish record:")
    report_block("  completed-with-finish (explicit finish record)", strict)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
