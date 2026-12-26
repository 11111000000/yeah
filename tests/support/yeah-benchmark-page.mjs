/* The page of the benchmark draws what the runner wrote.
 *
 * The page is site/benchmark/index.html and its script is
 * site/benchmark/bench.js; the script's first part is pure -- functions
 * from data to strings -- and this file holds those functions to what
 * they say.  It reads the script as it is, builds small journals and
 * runs of its own, and reads the published data once, end to end.
 *
 * Run by tests/checks/check-the-benchmark-page-draws-what-the-runner-wrote.sh. */

import test from "node:test";
import assert from "node:assert/strict";
import { createRequire } from "node:module";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(here, "../..");
const require = createRequire(import.meta.url);
const B = require(path.join(root, "site/benchmark/bench.js"));
const page = fs.readFileSync(path.join(root, "site/benchmark/index.html"), "utf8");
const data = path.join(root, "site/benchmark/data");
const read = (name) => JSON.parse(fs.readFileSync(path.join(data, name), "utf8"));

const count = (text, needle) => text.split(needle).length - 1;

/* a record of the site, as the exporter writes it */
function record(task, harness, status, extra) {
  return Object.assign({
    seq: 1, task: task, title: "The " + task, category: "read", harness: harness, status: status,
    check_exit: status === "passed" ? 0 : 1, reason: "the check exited " + (status === "passed" ? 0 : 1),
    input_tokens: 100, output_tokens: 10, tool_calls: 2, model_requests: 2, result_share: 1,
    wall_clock_seconds: 10, started_at: "2099-12-31T00:00:00Z", check_seconds: 0.5,
    journal: "sessions/bench-" + task + ".jsonl", transcript: null
  }, extra || {});
}

const sides = [
  { harness: "yeah", model: "m", journal: "read", transcripts: 0, tasks: 4, passed: 4, failed: 0, blocked: 0, skipped: 0,
    not_available: 0, input_tokens: 100, output_tokens: 20, tokens_known: true, tool_calls: 8, model_requests: 8,
    wall_clock_median: 10, wall_clock_median_passed: 10, wall_total: 40, result_share_median: 1 },
  { harness: "pi", model: null, journal: "not read", transcripts: 0, tasks: 4, passed: 3, failed: 1, blocked: 0, skipped: 0,
    not_available: 0, input_tokens: 0, output_tokens: 0, tokens_known: false, tool_calls: 0, model_requests: 0,
    wall_clock_median: 6, wall_clock_median_passed: 4, wall_total: 24, result_share_median: null }
];
const index = [
  { run: "20991231T235959Z", started_at: "2099-12-31T23:59:59Z", finished_at: "2100-01-01T00:10:00Z", set: "parity-set-v4",
    model: "m", yeah_version: "9.9.9", yeah_commit: "c", yeah_dirty: false, emacs_version: "30.2", header: true,
    note: "a fixture", compare: true, harnesses: ["yeah", "pi"], journals: "present", tasks: 4, passed: 4, failed: 0,
    blocked: 0, skipped: 0, other: 0, input_tokens: 100, output_tokens: 20, tool_calls: 8, model_requests: 8,
    wall_clock_median: 10, sides: sides },
  { run: "20991230T235959Z", when: "2099-12-30T23:59:59Z", set: "parity-set-v4", model: "m", yeah_version: null,
    yeah_commit: null, yeah_dirty: null, emacs_version: null, header: false, note: null, compare: false,
    harnesses: ["yeah"], journals: "none", tasks: 1, passed: 1, failed: 0, blocked: 0, skipped: 0, other: 0,
    input_tokens: 7, output_tokens: 3, tool_calls: 1, model_requests: 1, wall_clock_median: 1 }
];
const history = { runs: [
  { run: "20991101T000000Z", when: "2099-11-01T00:00:00Z", granularity: "aggregate", records_kept: false, set: "pilot-10",
    model: "old", yeah_version: "1.0.0", compare: true, harnesses: ["yeah", "pi"],
    sides: [{ harness: "yeah", tasks: 10, passed: 9 }, { harness: "pi", tasks: 10, passed: 10 }], source: "docs/x" },
  { run: null, when: "2099-11-02", when_precision: "day", granularity: "aggregate", records_kept: false, set: null,
    model: null, yeah_version: "1.0.0", compare: false, harnesses: ["yeah"],
    sides: [{ harness: "yeah", tasks: 1, passed: 1, wall_total: 38.8 }], source: "site/x" }
] };
const tasks = { set: "parity-set-v4", categories: ["read", "edit"], tasks: [
  { id: "a", title: "Read a file", category: "read" },
  { id: "b", title: "Edit a file", category: "edit" }
] };

test("the page is the frame: seven windows, a tab and a Buffers entry for each", () => {
  const windows = ["*scoreboard*", "*race*", "*tasks*", "*cost*", "*journal*", "*sessions*", "*method*"];
  for (const name of windows) {
    assert.ok(page.includes('data-buffer="' + name + '"'), "the window " + name + " is not on the page");
    assert.ok(count(page, 'data-buffer="' + name + '"') >= 2, "the window " + name + " has no tab");
    assert.ok(page.includes('>' + name + "</a>"), "the Buffers menu does not list " + name);
  }
  assert.equal(count(page, 'data-buffer="*benchmark*"'), 1, "the page itself is one site tab");
  assert.ok(page.includes('href="#top">*benchmark*</a>'), "the Buffers menu lists the page itself");
  assert.equal(count(page, 'class="tab tab--site"'), 5, "the tab bar carries the five pages");
  assert.equal(count(page, '<script src="bench.js"></script>'), 1, "the page loads its script once");
  assert.equal(count(page, '<script src="../script.js"></script>'), 1, "the page loads the script of the frame once");
  assert.equal(count(page, "/* The benchmark results, live"), 0, "the old widget is gone from the page");
});

test("no number of a run is typed into the page by hand", () => {
  const a = page.indexOf("<!-- bench-snapshot:begin -->");
  const b = page.indexOf("<!-- bench-snapshot:end -->");
  assert.ok(a > 0 && b > a, "the page carries the two marks of the static picture, in order");
  assert.equal(count(page, "<!-- bench-snapshot:begin -->"), 1);
  assert.equal(count(page, "<!-- bench-snapshot:end -->"), 1);
  /* two places may hold numbers: the static picture, which the exporter
   * writes, and the window of the method, which quotes the floors the
   * owner declared.  Everywhere else the page reads; it does not type. */
  const method = page.indexOf('id="method"');
  const methodEnd = page.indexOf("</section>", method);
  assert.ok(method > 0 && methodEnd > method, "the page has the window of the method");
  const outside = page.slice(0, a) + page.slice(b, method) + page.slice(methodEnd);
  assert.equal(outside.search(/20\d{6}T\d{6}Z/), -1, "a run id is typed into the page");
  assert.equal(outside.search(/\b\d+ of \d+\b/), -1, "a count of tasks is typed into the page");
  assert.equal(outside.search(/\d{4}-\d{2}-\d{2}/), -1, "a date of a run is typed into the page");
  assert.equal(outside.search(/<circle|<polyline|<path class="bench-svg/), -1, "a chart is typed into the page");
  assert.equal(outside.search(/\d+(\.\d+)?&nbsp;s\b/), -1, "a wall clock is typed into the page");
});

test("the script parses without the page and exports its functions", () => {
  for (const name of ["allRuns", "svgHistory", "svgRadar", "svgRace", "svgScatter", "htmlRace", "htmlCost",
    "htmlRunCards", "htmlStrip", "htmlMatrix", "journalOf", "htmlJournal", "highlight", "verdictOf"]) {
    assert.equal(typeof B[name], "function", name + " is not exported");
  }
});

test("the history draws one mark per run and harness, and hollow what was not kept", () => {
  const runs = B.allRuns(index, history);
  assert.deepEqual(runs.map((run) => run.source), ["history", "history", "runner", "runner"]);
  const svg = B.svgHistory(runs);
  /* the comparison (two sides), the run of Yeah alone, the two aggregates (2 + 1) */
  assert.equal(count(svg, '<circle class="bench-svg__mark'), 2 + 1 + 2 + 1);
  assert.equal(count(svg, " is-history"), 3, "an aggregate wears the hollow mark");
  assert.ok(svg.includes('role="img" aria-label="The share of the tasks passed'), "the picture says what it is");
  assert.ok(svg.includes("yeah 4 of 4"), "the label carries the numbers");
  assert.ok(svg.includes("Yeah v9.9.9") || svg.includes("Yeah v" + "9.9.9"), "the block names the version of Yeah");
  assert.ok(svg.includes("records not kept"), "the caption says what a hollow mark is");
  assert.equal(count(svg, '<table class="ref-table bench-table">'), 1, "the picture carries its numbers");
  assert.equal(count(svg, "bench-svg__separator"), 2, "a line stands between the three blocks");
});

test("the criteria of a comparison are scaled against the better side, and a missing journal is said", () => {
  const run = B.allRuns(index, history)[3];
  const criteria = B.criteriaOf(run);
  const byId = Object.fromEntries(criteria.map((criterion) => [criterion.id, criterion]));
  assert.deepEqual(byId.solved.sides.map((side) => side.scale), [1, 0.75]);
  assert.deepEqual(byId.speed.sides.map((side) => [side.harness, B.num(side.scale, 2)]), [["yeah", 0.4], ["pi", 1]]);
  /* tools per passed task: yeah 2, pi without a journal */
  assert.equal(byId.tools.sides[0].scale, 1);
  assert.equal(byId.tools.sides[1].scale, null);
  assert.equal(byId.tools.sides[1].shown, "no journal");
  assert.equal(byId.tokens.sides[1].scale, null);
  assert.equal(byId.reach.sides[0].scale, 1);
  const svg = B.svgRadar(criteria, "The criteria", "0 to 1");
  assert.ok(svg.includes("is-partial"), "a side without a journal is drawn as a partial polygon");
  assert.ok(svg.includes("pi has no journal for few tools"), "the note names the criteria without a number");
  assert.ok(svg.includes('role="img"'), "the dial says what it is");
});

test("the categories of the set are counted per harness", () => {
  const records = [record("a", "yeah", "passed"), record("b", "yeah", "failed", { category: "edit", seq: 2 }),
    record("a", "pi", "passed", { seq: 3 }), record("b", "pi", "passed", { category: "edit", seq: 4 })];
  const shares = B.categoryShares(records, tasks.categories);
  assert.deepEqual(shares.map((line) => line.sides.map((side) => side.passed + " of " + side.ran)), [["1 of 1", "1 of 1"], ["0 of 1", "1 of 1"]]);
  assert.equal(B.categorySummary(shares), "reading (yeah 1 of 1, pi 1 of 1); code (yeah 0 of 1, pi 1 of 1)");
});

test("the race places every task on the line of time, and says when it cannot", () => {
  const timed = B.raceOf([
    record("a", "yeah", "passed", { started_at: "2099-12-31T00:00:00Z", wall_clock_seconds: 10 }),
    record("a", "pi", "failed", { started_at: "2099-12-31T00:00:10Z", wall_clock_seconds: 5, journal: null, transcript: "sessions/pi--a.log" }),
    record("b", "yeah", "passed", { seq: 3, started_at: "2099-12-31T00:00:15Z", wall_clock_seconds: 20 })
  ]);
  assert.equal(timed.timed, true);
  assert.deepEqual(timed.lanes.map((lane) => lane.harness), ["yeah", "pi"]);
  assert.deepEqual(timed.lanes[0].tasks.map((task) => [task.t0, task.t1]), [[0, 10], [15, 35]]);
  assert.deepEqual(B.cumulative(timed.lanes[0]).map((point) => point.passed), [0, 1, 2]);
  assert.deepEqual(B.cumulative(timed.lanes[1]).map((point) => point.passed), [0, 0], "a failure leaves the line where it is");
  assert.equal(B.num(timed.span, 1), 35);
  const svg = B.svgRace(timed, "a run");
  assert.ok(svg.includes("yeah passed 2 of 2 in 35 s; pi passed 0 of 1 in 15 s"), "the picture carries the outcome");
  const bars = B.htmlRace(timed, { run: "20991231T235959Z" });
  assert.equal(count(bars, 'class="bench-race__bar is-yeah'), 2);
  assert.equal(count(bars, 'class="bench-race__bar is-other bench-status-bg--failed'), 1, "a failure wears its colour over its harness");
  assert.ok(bars.includes('data-journal="20991231T235959Z|a|pi"'), "a bar opens the journal of its task");

  const untimed = B.raceOf([record("a", "yeah", "passed", { started_at: null }), record("b", "yeah", "passed", { started_at: null, seq: 2, wall_clock_seconds: 30 })]);
  assert.equal(untimed.timed, false);
  assert.deepEqual(untimed.lanes[0].tasks.map((task) => task.t0), [0, 10]);
  assert.ok(B.htmlRace(untimed, { run: "r" }).includes("kept no instant per task"), "the page says that the placement is an approximation");
});

test("the verdict is drawn only where a floor was declared", () => {
  const run = B.allRuns(index, history)[3];
  const verdict = B.verdictOf(run);
  assert.ok(verdict.validity.startsWith("valid for parity: 4 tasks ran"), verdict.validity);
  assert.ok(verdict.parity.includes("were not renewed for parity-set-v4"), "no verdict on a set whose floors were not renewed");
  assert.equal(B.num(verdict.costRatio, 2), 2.5, "the wall clock of Yeah is two and a half times the other per passed task");
  assert.ok(verdict.cost.startsWith("cost-flag"), "a ratio above 2 is a cost-flag: " + verdict.cost);
  const strip = B.htmlStrip(verdict);
  assert.ok(strip.includes('>' + verdict.yeah.passed + '<small> of ' + verdict.yeah.tasks + "</small>"), "the strip is drawn");
  assert.ok(strip.includes("parity is not claimed"));
  const solo = B.verdictOf(B.allRuns(index, history)[2]);
  assert.equal(solo.parity, null, "a run without a competitor has no verdict at all");
  assert.ok(B.htmlStrip(solo).includes("No competitor ran in this run"));
});

test("the journal of Yeah folds into steps: the tools, the permissions, the usage", () => {
  const events = [
    { type: "header", timestamp: "2099-12-31T00:00:00+0000" },
    { type: "user-message", payload: "Do the task.", timestamp: "2099-12-31T00:00:00+0000" },
    { type: "turn-start", timestamp: "2099-12-31T00:00:00+0000" },
    { type: "request-started", timestamp: "2099-12-31T00:00:01+0000" },
    { type: "usage", input: 2100, output: 44, timestamp: "2099-12-31T00:00:03+0000" },
    { type: "reasoning", payload: "Read the file first.", timestamp: "2099-12-31T00:00:03+0000" },
    { type: "tool-request", tool: "bash", kind: "execute", named_args: { command: "ls -la" }, tool_call_id: "c1", timestamp: "2099-12-31T00:00:03+0000" },
    { type: "permission-request", action: "bash", resource: "ls -la", tool_call_id: "c1", timestamp: "2099-12-31T00:00:03+0000" },
    { type: "permission-decision", effect: "allow", reply: ":once", tool_call_id: "c1", timestamp: "2099-12-31T00:00:03+0000" },
    { type: "tool-end", tool: "bash", ok: true, payload: "<script>alert(1)</script>\n" + "x".repeat(900), duration_ms: 7, exit_code: 0, tool_call_id: "c1", timestamp: "2099-12-31T00:00:03+0000" },
    { type: "request-started", timestamp: "2099-12-31T00:00:05+0000" },
    { type: "usage", input: 2300, output: 20, timestamp: "2099-12-31T00:00:07+0000" },
    { type: "assistant-message", payload: "It is done.", timestamp: "2099-12-31T00:00:07+0000" },
    { type: "nudge", payload: "call finish", timestamp: "2099-12-31T00:00:07+0000" },
    { type: "request-started", timestamp: "2099-12-31T00:00:08+0000" },
    { type: "usage", input: 2500, output: 96, timestamp: "2099-12-31T00:00:09+0000" },
    { type: "tool-request", tool: "finish", kind: "other", named_args: { summary: "All good." }, tool_call_id: "c2", timestamp: "2099-12-31T00:00:09+0000" },
    { type: "tool-end", tool: "finish", ok: true, payload: "", duration_ms: 0, exit_code: 0, tool_call_id: "c2", timestamp: "2099-12-31T00:00:09+0000" },
    { type: "finish", summary: "All good.", timestamp: "2099-12-31T00:00:09+0000" },
    { type: "turn-end", state: "completed", timestamp: "2099-12-31T00:00:09+0000" },
    { type: "usage-summary", input: 6900, output: 160, timestamp: "2099-12-31T00:00:09+0000" }
  ];
  const journal = B.journalOf(events.map((event) => JSON.stringify(event)).join("\n") + "\n");
  const steps = B.stepList(journal);
  assert.equal(steps.length, 3, "three requests, three steps");
  assert.deepEqual(steps.map((step) => step.tokensIn), [2100, 2300, 2500], "the usage of a request lands on its step");
  assert.equal(steps[0].tools.length, 1);
  assert.equal(steps[0].tools[0].kind, "bash");
  assert.deepEqual(steps[0].tools[0].permission, { effect: "allow", reply: ":once" });
  assert.equal(steps[0].tools[0].durationMs, 7);
  assert.equal(steps[0].finish, null);
  assert.equal(steps[2].finish, "All good.", "the summary of finish belongs to the step that finished");
  assert.equal(steps[0].reasoning[0], "Read the file first.");
  assert.deepEqual(steps[1].text, ["It is done."]);
  assert.equal(journal.steps.filter((entry) => entry.kind === "notice").length, 1, "a nudge is a notice between the steps");

  const html = B.htmlJournal(journal, record("a", "yeah", "passed"), { run: "20991231T235959Z", when: "2099-12-31T23:59:59Z" });
  assert.equal(count(html, '<section class="bench-step"'), 3, "a card per step");
  assert.ok(html.includes("bench-tool--bash") && html.includes("bench-tool--finish"), "the tools wear their faces");
  assert.ok(html.includes("allow :once"), "the decision of the permission is on the card");
  assert.ok(html.includes('<details class="bench-tool__result">'), "a long result folds");
  assert.ok(html.includes("<details class=\"bench-step__reasoning\">"), "the reasoning folds shut");
  assert.ok(html.includes("bench-notice--nudge"), "the notice is on the page");
  assert.equal(html.includes("<script>"), false, "a script in a tool result stays text");
  assert.ok(html.includes("&lt;script&gt;alert(1)&lt;/script&gt;"), "as escaped text");
  assert.ok(html.includes('href="data/20991231T235959Z/sessions/bench-a.jsonl"'), "the raw file is one click away");
  assert.equal(count(html, 'class="bench-rail__node"'), 3, "the rail has a node per step");
  assert.ok(html.includes("bench-swim__seg"), "the strip of time is drawn");
});

test("the journal a harness prints folds into the same steps", () => {
  const events = [
    { type: "session", version: 3, timestamp: "2099-12-31T00:00:00.000Z" },
    { type: "message_end", message: { role: "user", content: [{ type: "text", text: "Do the task." }] } },
    { type: "message_start", message: { role: "assistant", timestamp: 1000 } },
    { type: "message_update", delta: "x" },
    { type: "message_end", message: { role: "assistant", timestamp: 4000, usage: { input: 2100, output: 44, cacheRead: 0 },
      content: [{ type: "thinking", thinking: "Read first." }, { type: "toolCall", id: "c1", name: "read", arguments: { path: "/tmp/a" } }] } },
    { type: "tool_execution_start", toolCallId: "c1", toolName: "read", args: { path: "/tmp/a" } },
    { type: "tool_execution_end", toolCallId: "c1", toolName: "read", result: { content: [{ type: "text", text: "hello" }] } },
    { type: "message_start", message: { role: "assistant", timestamp: 6000 } },
    { type: "message_end", message: { role: "assistant", timestamp: 9000, usage: { input: 2300, output: 20 },
      content: [{ type: "text", text: "It is done." }], stopReason: "stop" } },
    { type: "agent_end", messages: [] }
  ];
  const journal = B.journalOf(events.map((event) => JSON.stringify(event)).join("\n") + "\n");
  assert.equal(journal.shape, "pi");
  const steps = B.stepList(journal);
  assert.equal(steps.length, 2);
  assert.equal(steps[0].modelMs, 3000);
  assert.equal(steps[0].toolsMs, 2000, "the tools ran in the gap between the answers");
  assert.equal(steps[0].toolsApprox, true);
  assert.equal(steps[0].tools[0].durationMs, 2000);
  assert.equal(B.resultText(steps[0].tools[0]), "hello", "the result of a tool is read out of the blocks of its content");
  assert.deepEqual(steps[0].reasoning, ["Read first."]);
  assert.equal(journal.prompt, "Do the task.");
  const html = B.htmlJournal(journal, record("a", "pi", "passed", { journal: "sessions/pi--a.jsonl" }), { run: "20991231T235959Z", when: "2099-12-31T23:59:59Z" });
  assert.ok(html.includes("until the next request"), "the page says that the time of the tools is the gap");
  assert.ok(html.includes("bench-tool--read"));
  assert.ok(html.includes("/tmp/a"));
});

test("the colour of code is the font-lock, and the markup stays text", () => {
  assert.equal(B.highlight("<b> & \"q\"", "text"), "&lt;b&gt; &amp; &quot;q&quot;");
  const elisp = B.highlight('(defun f (x) ; a comment\n  (format "%d" x))', "elisp");
  assert.ok(elisp.includes('<span class="tok-k">defun</span>'));
  assert.ok(elisp.includes('<span class="tok-c">; a comment</span>'));
  assert.ok(elisp.includes('<span class="tok-b">format</span>'));
  assert.ok(B.highlight("ls -la && cat f.sh # list", "bash").includes('<span class="tok-c"># list</span>'));
  const diff = B.highlight("--- a\n+++ b\n@@ -1 +1 @@\n-old\n+new", "diff");
  assert.ok(diff.includes('<span class="tok-e">-old</span>') && diff.includes('<span class="tok-k">@@ -1 +1 @@</span>'));
  const json = B.highlight('{"a": 1, "b": [true, null]}', "json");
  assert.ok(json.includes('<span class="tok-k">&quot;a&quot;</span>') && json.includes('<span class="tok-n">1</span>') && json.includes('<span class="tok-b">true</span>'));
  assert.equal(B.highlight('x < y', "text").includes("<"), false);
});

test("the matrix opens a journal where there is one and only there", () => {
  const runs = B.allRuns(index, history).slice(2);
  const recordsOf = { "20991231T235959Z": [record("a", "yeah", "passed"), record("a", "pi", "failed", { seq: 2 })] };
  assert.equal(count(B.htmlMatrix(runs, tasks, recordsOf), "is-empty"), 3, "a run without a record of a task shows an empty cell");
  const matrix = B.htmlMatrix(runs, tasks, recordsOf);
  assert.equal(count(matrix, 'data-journal="20991231T235959Z|a|yeah"'), 1);
  assert.equal(count(matrix, 'data-journal="20991231T235959Z|a|pi"'), 1);
  assert.equal(count(matrix, "bench-mx__group"), 2, "the tasks stand under their categories");
  const pruned = B.htmlMatrix([Object.assign({}, runs[0], { journals: "pruned" })], tasks, recordsOf);
  assert.equal(count(pruned, "data-journal="), 0, "a run whose journals are gone opens nothing");
});

test("every figure says what it is and carries its numbers", () => {
  const runs = B.allRuns(index, history);
  const records = [record("a", "yeah", "passed"), record("b", "pi", "passed", { seq: 2 })];
  const figures = [
    B.svgHistory(runs), B.svgRadar(B.criteriaOf(runs[3]), "c", "u"),
    B.svgRace(B.raceOf(records), "r"), B.svgScatter(records, runs[3])
  ];
  for (const figure of figures) {
    assert.ok(figure.startsWith('<figure class="bench-fig">'), "a figure");
    assert.ok(figure.includes('role="img" aria-label="'), "the picture says what it is");
    assert.ok(figure.includes("<figcaption"), "the picture has a caption");
    assert.equal(count(figure, '<details class="bench-data"><summary>The numbers behind this picture</summary>'), 1);
    assert.ok(figure.endsWith("</figure>"));
  }
});

test("the published data draws end to end, and the page types nothing it did not read", () => {
  const published = read("index.json");
  const runs = B.allRuns(published, read("history.json"));
  assert.ok(runs.length >= 1, "a run is published");
  const svg = B.svgHistory(runs);
  const sides = runs.reduce((total, run) => total + run.sides.filter((side) => side.tasks > 0).length, 0);
  assert.equal(count(svg, '<circle class="bench-svg__mark'), sides, "a mark per side of a run");
  const latest = B.latestWithRecords(runs);
  assert.ok(latest && latest.source === "runner", "the page opens on a run of the runner");
  const records = read(latest.run + ".json");
  assert.doesNotThrow(() => {
    B.htmlRace(B.raceOf(records), latest);
    B.svgRace(B.raceOf(records), B.labelOfRun(latest));
    B.svgScatter(records, latest);
    B.htmlCost(latest);
    B.svgRadar(B.criteriaOf(latest), "c", "u");
    B.htmlStrip(B.verdictOf(latest));
  });
  const strip = B.htmlStrip(B.verdictOf(latest));
  const yeah = B.yeahOf(latest);
  assert.ok(strip.includes(">" + yeah.passed + '<small> of ' + yeah.tasks + "</small>"), "the strip says what the index says");
  /* every journal the newest run keeps, read and folded */
  const taskSet = read("tasks.json");
  let folded = 0;
  for (const entry of records) {
    const file = entry.journal || entry.transcript;
    if (!file) { continue; }
    const whole = path.join(data, latest.run, file);
    if (!fs.existsSync(whole)) { continue; }
    const journal = B.journalOf(fs.readFileSync(whole, "utf8"));
    assert.ok(journal.steps.length > 0, "the journal of " + entry.task + " holds a step");
    assert.equal(JSON.stringify(journal.steps).includes("<script>"), false);
    folded += 1;
  }
  assert.ok(folded >= 1, "a journal was folded");
  assert.equal(taskSet.set, "parity-set-v4");
  assert.equal(taskSet.tasks.length, 27, "the task set is the manifest's");
  assert.equal(records.length, latest.sides.reduce((total, side) => total + side.tasks, 0), "the records are the sides");
});
