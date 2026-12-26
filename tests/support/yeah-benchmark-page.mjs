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
    model: "old", left: "2099-11-30", yeah_version: "1.0.0", compare: true, harnesses: ["yeah", "pi"],
    sides: [{ harness: "yeah", tasks: 10, passed: 9 }, { harness: "pi", tasks: 10, passed: 10 }], source: "docs/x" },
  { run: null, when: "2099-11-02", when_precision: "day", granularity: "aggregate", records_kept: false, set: null,
    model: null, yeah_version: "1.0.0", compare: false, harnesses: ["yeah"],
    sides: [{ harness: "yeah", tasks: 1, passed: 1, wall_total: 38.8 }], source: "site/x" }
] };
const tasks = { set: "parity-set-v4", categories: ["read", "edit"], tasks: [
  { id: "a", title: "Read a file", category: "read" },
  { id: "b", title: "Edit a file", category: "edit" }
] };

/* a full run of the standing set that Yeah made alone, newer than every other */
const soloRun = () => ({ run: "21000101T000000Z", started_at: "2100-01-01T00:00:00Z", set: "parity-set-v4", model: "m",
    yeah_version: "10.0.0", yeah_commit: "d", yeah_dirty: false, emacs_version: "30.2", header: true, note: null,
    compare: false, harnesses: ["yeah"], journals: "present", tasks: 4, passed: 4, failed: 0, blocked: 0, skipped: 0,
    other: 0, input_tokens: 120, output_tokens: 12, tool_calls: 8, model_requests: 8, wall_clock_median: 8,
    sides: [Object.assign({}, sides[0], { model: "m", wall_clock_median_passed: 8, wall_total: 32 })] });

test("the page is the frame: seven windows, a tab and a Buffers entry for each", () => {
  const windows = ["*scoreboard*", "*race*", "*tasks*", "*cost*", "*journal*", "*sessions*", "*method*"];
  for (const name of windows) {
    assert.ok(page.includes('data-buffer="' + name + '"'), "the window " + name + " is not on the page");
    assert.ok(count(page, 'data-buffer="' + name + '"') >= 2, "the window " + name + " has no tab");
    assert.ok(page.includes('>' + name + "</a>"), "the Buffers menu does not list " + name);
  }
  assert.equal(count(page, 'data-buffer="*benchmark*"'), 1, "the page itself is one site tab");
  assert.ok(page.includes('href="#top">*benchmark*</a>'), "the Buffers menu lists the page itself");
  assert.equal(count(page, 'class="tab tab--site"'), 10, "the tab bar carries the ten pages of the site");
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
  assert.equal(page.search(/MiniMax|minimax\.io/i), -1, "the page names no provider the project left (2026-12-08)");
});

test("the script parses without the page and exports its functions", () => {
  for (const name of ["allRuns", "matchUp", "measureRows", "svgHeadToHead", "svgRadar", "svgRace", "svgCostStrips", "logTicks",
    "svgTaskDiff", "taskDiff", "svgCostStrips", "logTicks", "htmlRace", "htmlCost", "htmlRunCards", "htmlStrip", "htmlMatrix",
    "htmlRunTable", "htmlEarlier", "htmlCategories", "journalOf", "htmlJournal", "highlight", "verdictOf", "raceHasStory"]) {
    assert.equal(typeof B[name], "function", name + " is not exported");
  }
});

test("the match-up pairs the latest full run of each harness, and says when they ran apart", () => {
  const runs = B.allRuns(index, history);
  const same = B.matchUp(runs, "parity-set-v4");
  assert.equal(same.yeah.run.run, "20991231T235959Z", "the newest full run of Yeah");
  assert.equal(same.other.side.harness, "pi");
  assert.equal(same.other.run.run, "20991231T235959Z");
  assert.equal(same.sameRun, true, "both ran in the same run");
  const solo = soloRun();
  const apart = B.matchUp(B.allRuns(index.concat([solo]), history), "parity-set-v4");
  assert.equal(apart.yeah.run.run, solo.run, "Yeah is read from its newest run");
  assert.equal(apart.other.run.run, "20991231T235959Z", "the competitor keeps the run it already ran");
  assert.equal(apart.sameRun, false);
  assert.deepEqual(apart.pool.map((run) => run.run), [solo.run, "20991231T235959Z"], "the pool is every full run of the set and model, the latest first");
  /* no comparison mixes models: on another model the competitor is not a match */
  const elsewhere = B.matchUp(B.allRuns(index.concat([Object.assign({}, solo, { model: "another" })]), history), "parity-set-v4");
  assert.equal(elsewhere.yeah.run.run, solo.run);
  assert.equal(elsewhere.other, null);
  /* a spot run of one task is not what a reader opens on */
  const spot = Object.assign({}, solo, { run: "21000102T000000Z", started_at: "2100-01-02T00:00:00Z", tasks: 1, passed: 1,
    sides: [Object.assign({}, solo.sides[0], { tasks: 1, passed: 1 })] });
  assert.equal(B.matchUp(B.allRuns(index.concat([solo, spot]), history), "parity-set-v4").yeah.run.run, solo.run);
});

/* the sides of the fixture, in the shape the script reads after the index */
const readSides = (list) => list.map((side) => B.sideFromFields(side.harness, side));

test("the measures stand side by side with their numbers: the better side ticked, a tie unticked", () => {
  const rows = B.measureRows(readSides(sides));
  const byId = Object.fromEntries(rows.map((row) => [row.id, row]));
  assert.deepEqual(rows.map((row) => row.id), ["solved", "seconds", "tools", "requests", "tokensIn", "tokensOut"]);
  assert.deepEqual(byId.solved.sides.map((side) => [side.shown, side.wins]), [["4 of 4", true], ["3 of 4", false]]);
  assert.deepEqual(byId.seconds.sides.map((side) => [side.harness, side.shown, side.wins, B.num(side.scale, 2)]),
    [["yeah", "10 s median", false, 0.4], ["pi", "4 s median", true, 1]]);
  assert.deepEqual(byId.tools.sides.map((side) => [side.shown, side.scale]), [["2 calls", 1], ["no journal", null]]);
  assert.deepEqual(byId.requests.sides.map((side) => side.shown), ["2 requests", "no journal"]);
  assert.deepEqual(byId.tokensIn.sides.map((side) => side.shown), ["25 tokens", "no journal"]);
  assert.deepEqual(byId.tokensOut.sides.map((side) => side.shown), ["5 tokens", "no journal"]);
  /* a tie puts both at the rim and ticks neither */
  const tied = B.measureRows([readSides(sides)[0], Object.assign({}, readSides(sides)[0], { harness: "pi" })]);
  assert.ok(tied.every((row) => row.sides.every((side) => side.scale === 1 && side.wins === false)));
  const match = { set: "parity-set-v4", model: "m", sameRun: false,
    yeah: { run: { run: "21000101T000000Z", when: "2100-01-01T00:00:00Z", yeahVersion: "10.0.0" }, side: readSides(sides)[0] },
    other: { run: { run: "20991231T235959Z", when: "2099-12-31T23:59:59Z", yeahVersion: "9.9.9" }, side: readSides(sides)[1] } };
  const bars = B.svgHeadToHead(rows, match);
  assert.equal(count(bars, '<rect class="bench-svg__hbar'), 12, "two bars per measure");
  assert.equal(count(bars, 'class="bench-svg__best'), 2, "a tick only where the sides differ: solved and seconds");
  assert.equal(count(bars, 'class="bench-svg__range'), 0, "without the pool of the runs there is no spread to draw");
  assert.ok(bars.includes("a measure with a number on both sides and no tick is a tie"), "the caption says what a missing tick means");
  assert.ok(bars.includes("no journal"), "a side without a journal says so in its number");
  assert.ok(bars.includes("Measured in different runs"), "the caption says the runs are not one");
  assert.ok(bars.includes("Head to head on parity-set-v4. tasks passed: yeah 4 of 4, pi 3 of 4;"), "the label carries the numbers");
  assert.equal(count(bars, '<table class="ref-table bench-table">'), 1, "the picture carries its numbers");
  const dial = B.svgRadar(rows, "The shape of the same six measures", "The bars carry the numbers.");
  assert.ok(dial.includes("is-partial"), "a side without a journal is drawn as a partial polygon");
  assert.ok(dial.includes("pi has no journal for few tools"), "the note names the measures without a number");
  assert.ok(dial.includes("10 s · 4 s"), "the numbers of both sides stand under the name of the measure");
  assert.ok(dial.includes('role="img"'), "the dial says what it is");
});

test("the spread over the runs stands under each bar, and a lead holds only when every pair of runs keeps it", () => {
  /* pi with a journal, steady in both runs; and a second full run, twelve
   * hours earlier, in which Yeah was slower and thirstier */
  const piRead = Object.assign({}, sides[1], { tokens_known: true, journal: "read", wall_clock_median_passed: 4, model_requests: 6,
    tool_calls: 20, input_tokens: 120, output_tokens: 16 });
  const latest = Object.assign({}, index[0], { sides: [sides[0], piRead] });
  const earlier = { run: "20991231T120000Z", started_at: "2099-12-31T12:00:00Z", finished_at: "2099-12-31T12:10:00Z", set: "parity-set-v4",
    model: "m", yeah_version: "9.9.8", yeah_commit: "c", yeah_dirty: false, emacs_version: "30.2", header: true, note: null, compare: true,
    harnesses: ["yeah", "pi"], journals: "present", tasks: 4, passed: 4, failed: 0, blocked: 0, skipped: 0, other: 0, input_tokens: 400,
    output_tokens: 20, tool_calls: 8, model_requests: 8, wall_clock_median: 20,
    sides: [Object.assign({}, sides[0], { wall_clock_median_passed: 20, input_tokens: 400 }), piRead] };
  const match = B.matchUp(B.allRuns([index[1], latest, earlier], history), "parity-set-v4");
  assert.deepEqual(match.pool.map((run) => run.run), ["20991231T235959Z", "20991231T120000Z"]);
  const rows = B.measureRows([match.yeah.side, match.other.side], match.pool);
  const byId = Object.fromEntries(rows.map((row) => [row.id, row]));
  const shape = (side) => [side.runs, side.range && [side.range.min, side.range.max, side.range.runs], side.wins, side.holds];
  assert.deepEqual(byId.seconds.sides.map(shape), [[2, [10, 20, 2], false, false], [2, [4, 4, 2], true, true]],
    "pi beat Yeah in every pair of the runs: the lead holds");
  assert.deepEqual(byId.tokensIn.sides.map((side) => [side.wins, side.holds, side.range && [side.range.min, side.range.max]]),
    [[true, false, [25, 100]], [false, false, [40, 40]]],
    "Yeah won the latest run on the tokens in, and an earlier run of Yeah sat above every run of pi: the lead is pale");
  assert.deepEqual(byId.solved.sides.map((side) => [side.wins, side.holds]), [[true, true], [false, false]]);
  assert.deepEqual(byId.requests.sides.map((side) => side.wins), [false, false], "two against two is a tie, whatever the runs");
  const svg = B.svgHeadToHead(rows, match);
  assert.equal(count(svg, 'class="bench-svg__range is-yeah'), 6, "a spread for every measure Yeah wrote in both runs");
  assert.equal(count(svg, 'class="bench-svg__range is-other'), 6, "and for every measure pi wrote in both runs");
  assert.equal(count(svg, 'class="bench-svg__best"'), 4, "a solid tick where every pair of the runs keeps the lead");
  assert.equal(count(svg, 'class="bench-svg__best is-soft"'), 1, "a pale tick where the runs of the two overlap");
  assert.ok(svg.includes("a pale tick is a lead that the runs of the two do not keep apart"), "the caption says what a pale tick is");
  assert.ok(svg.includes("2 runs · 10 s–20 s") && svg.includes("2 runs · 4 s–4 s"), "the spread is written beside the bar");
  assert.ok(svg.includes("2 calls; from 2 to 2 over 2 runs; the better side on every pair of the runs"), "the table carries the spread");
  assert.ok(svg.includes("5.3 tokens; from 5.3 to 5.3 over 2 runs"), "two numbers that would round into one word keep a decimal");
  assert.equal(byId.tokensOut.extra, 1, "and only the row that needs it");
  assert.ok(svg.includes("25 tokens; from 25 to 100 over 2 runs; the better side of the latest runs, inside the spread of the runs"),
    "and the pale lead is named as one");
  const alone = B.measureRows([match.yeah.side, match.other.side]);
  assert.ok(alone.every((row) => row.sides.every((side) => side.range === null && side.runs === 0)), "without the pool no spread is invented");
});

test("the categories are counted per harness, and a full circle is not drawn", () => {
  const records = [record("a", "yeah", "passed"), record("b", "yeah", "failed", { category: "edit", seq: 2 }),
    record("a", "pi", "passed", { seq: 3 }), record("b", "pi", "passed", { category: "edit", seq: 4 })];
  const shares = B.categoryShares(records, tasks.categories);
  assert.deepEqual(shares.map((line) => line.sides.map((side) => side.passed + " of " + side.ran)), [["1 of 1", "1 of 1"], ["0 of 1", "1 of 1"]]);
  assert.equal(B.categorySummary(shares), "reading (yeah 1 of 1, pi 1 of 1); code (yeah 0 of 1, pi 1 of 1)");
  const table = B.htmlCategories(shares);
  assert.ok(table.includes("<table"), "a category somebody lost is a table");
  assert.ok(table.includes("0 passed of 1 run"));
  const whole = B.htmlCategories(B.categoryShares([record("a", "yeah", "passed"), record("b", "yeah", "passed", { category: "edit", seq: 2 }),
    record("a", "pi", "passed", { seq: 3 }), record("b", "pi", "passed", { category: "edit", seq: 4 })], tasks.categories));
  assert.ok(whole.includes("passed every task of every category") && !whole.includes("<table"), "where nothing differs, a sentence stands in for the chart");
});

test("task by task: the gap says who was faster, and the chart says how many", () => {
  const records = [record("a", "yeah", "passed", { wall_clock_seconds: 10 }), record("b", "yeah", "passed", { wall_clock_seconds: 30, seq: 2 }),
    record("a", "pi", "passed", { wall_clock_seconds: 25, seq: 1, run: "20991231T235959Z" }),
    record("b", "pi", "passed", { wall_clock_seconds: 12, seq: 2, run: "20991231T235959Z" })];
  const diff = B.taskDiff(records, ["b", "a"]);
  assert.deepEqual(diff.map((row) => row.task), ["b", "a"], "the tasks keep the order of the set");
  assert.deepEqual(diff.map((row) => row.gap), [-18, 15], "the gap is positive where Yeah was faster");
  const match = { yeah: { side: { harness: "yeah" } }, other: { side: { harness: "pi" } }, sameRun: false };
  const svg = B.svgTaskDiff(diff, match);
  assert.ok(svg.includes("yeah is the faster side on 1 of 2 tasks and pi on 1; the widest gap is 18 s on The b, in favour of pi."),
    "the header sums the picture");
  assert.equal(count(svg, 'class="bench-svg__diff is-yeah'), 1);
  assert.equal(count(svg, 'class="bench-svg__diff is-other'), 1);
  assert.ok(svg.includes("each in its own latest run"), "the caption says the tasks were met in different runs");
  assert.equal(count(svg, '<table class="ref-table bench-table">'), 1);
  assert.ok(svg.includes("10 s · 25 s"), "the seconds of both sides end the row");
  const lost = B.taskDiff([record("a", "yeah", "passed", { wall_clock_seconds: 10 }), record("a", "pi", "failed", { wall_clock_seconds: 4 })]);
  assert.equal(lost[0].gap, -6);
  assert.ok(B.svgTaskDiff(lost, match).includes("✗"), "a lost task wears its glyph");
});

test("the race places every task on the line of time, lane by run, and says when it cannot", () => {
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
  assert.ok(svg.includes("yeah passed 2 of 2 in 35 s; pi passed 0 of 1 in 5 s"), "the picture carries the outcome of each lane from its own start");
  assert.ok(svg.includes("Every lane counts from its own start"), "and says so");
  assert.equal(B.raceHasStory(timed), true, "a failure is a story");
  const bars = B.htmlRace(timed, { run: "20991231T235959Z" });
  assert.equal(count(bars, 'class="bench-race__bar is-yeah'), 2);
  assert.equal(count(bars, 'class="bench-race__bar is-other bench-status-bg--failed'), 1, "a failure wears its colour over its harness");
  assert.ok(bars.includes('data-journal="20991231T235959Z|a|pi"'), "a bar opens the journal of its task");

  /* two runs on one chart: the competitor's lane is its own run, and says so */
  const apart = B.raceOf([
    record("a", "yeah", "passed", { started_at: "2099-12-31T00:00:00Z", wall_clock_seconds: 10, run: "20991231T235959Z" }),
    record("a", "pi", "passed", { started_at: "2099-12-25T00:00:00Z", wall_clock_seconds: 50, run: "20991225T151155Z" })
  ]);
  assert.equal(apart.timed, true);
  assert.deepEqual(apart.lanes.map((lane) => [lane.harness, lane.run, B.num(lane.tasks[0].t0, 1), B.num(lane.elapsed, 1)]),
    [["yeah", "20991231T235959Z", 0, 10], ["pi", "20991225T151155Z", 0, 50]], "each lane starts at the first task of its own run");
  assert.equal(B.raceHasStory(apart), false, "where every side passed everything the step chart has no story");
  const html = B.htmlRace(apart, { run: "20991231T235959Z" });
  assert.ok(html.includes("from its run of 2099-12-25 15:11"), "the lane names the run it was measured in");
  assert.ok(html.includes('data-journal="20991225T151155Z|a|pi"'), "a bar opens the journal under the run of its record");

  const untimed = B.raceOf([record("a", "yeah", "passed", { started_at: null }), record("b", "yeah", "passed", { started_at: null, seq: 2, wall_clock_seconds: 30 })]);
  assert.equal(untimed.timed, false);
  assert.deepEqual(untimed.lanes[0].tasks.map((task) => task.t0), [0, 10]);
  assert.ok(B.htmlRace(untimed, { run: "r" }).includes("kept no instant per task"), "the page says that the placement is an approximation");
});

test("a verdict is drawn only where a floor was declared, and a match-up says when it was measured", () => {
  const run = B.allRuns(index, history)[3];
  const verdict = B.verdictOf(run);
  assert.ok(verdict.validity.startsWith("Valid for parity: 4 tasks ran"), verdict.validity);
  assert.ok(verdict.parity.includes("were not renewed for parity-set-v4"), "no verdict on a set whose floors were not renewed");
  assert.equal(B.num(verdict.costRatio, 2), 2.5, "the wall clock of Yeah is two and a half times the other per passed task");
  assert.ok(verdict.cost.startsWith("cost-flag"), "a ratio above 2 is a cost-flag: " + verdict.cost);
  assert.equal(verdict.sameRun, true);
  const strip = B.htmlStrip(verdict);
  assert.ok(strip.includes(">" + verdict.yeah.passed + '<small> of ' + verdict.yeah.tasks + "</small>"), "the strip is drawn");
  assert.ok(strip.includes("parity is not claimed"));
  assert.ok(strip.includes("Both harnesses ran in the same run"));
  const solo = B.verdictOf(B.allRuns(index, history)[2]);
  assert.equal(solo.parity, null, "a run without a competitor has no verdict at all");
  assert.ok(B.htmlStrip(solo).includes("No competitor has run on parity-set-v4 yet"), "and the strip says why");
  const apart = B.verdictOf(B.matchUp(B.allRuns(index.concat([soloRun()]), history), "parity-set-v4"));
  assert.equal(apart.sameRun, false);
  const apartStrip = B.htmlStrip(apart);
  assert.ok(apartStrip.includes("Measured in different runs: Yeah on 2100-01-01 00:00 on v10.0.0, pi on 2099-12-31 23:59"), "the strip says the runs are not one");
  assert.ok(apartStrip.includes("2026-12-26") === false);
});

test("the standing set has its table, and the rest of the history is folded", () => {
  const runs = B.allRuns(index, history);
  const match = B.matchUp(runs, "parity-set-v4");
  const table = B.htmlRunTable(runs, match);
  assert.ok(table.includes("The 2 runs in which both ran, taken together") === false, "one comparison run is not a repetition");
  assert.equal(count(table, "<tr>") - 1, 1, "the one full run of the set, without the header");
  assert.ok(table.includes("the latest run of Yeah; the latest run of pi"), "the row says that the page reads it");
  assert.ok(table.includes("Short runs on this set, not in the table: 2099-12-30 23:59 (1 task)"), "a short run is named, not hidden and not compared");
  const earlier = B.htmlEarlier(runs, match);
  assert.ok(earlier.startsWith('<details class="bench-more bench-earlier"><summary>Earlier task sets and other models: 2 runs before the standing set</summary>'));
  assert.ok(earlier.includes("yeah 9 of 10, pi 10 of 10") && earlier.includes("the records were not kept"), "the pilot stays what it was: a measurement of its day");
  assert.ok(earlier.includes("old — left 2099-11-30") && earlier.includes("a model marked as left is not a provider of Yeah any more"),
    "a provider the owner removed is marked as left where its name stands");
    /* a newer run Yeah made alone: a row of its own that says so, and the run of pi stays the one the page reads */
  const aloneRuns = B.allRuns(index.concat([soloRun()]), history);
  const aloneTable = B.htmlRunTable(aloneRuns, B.matchUp(aloneRuns, "parity-set-v4"));
  assert.ok(count(aloneTable, "<tr>") - 1 === 2 && aloneTable.includes("ran alone"), "the run Yeah made alone is a row of its own and says so");
  assert.ok(aloneTable.includes("the latest run of Yeah") && aloneTable.includes("the latest run of pi"), "each latest run is named in its row");
});

test("the cost: a dot per task in the lane of its harness, the median through them, one scale for both lanes", () => {
  const records = [
    record("a", "yeah", "passed", { tool_calls: 2, model_requests: 3, input_tokens: 900, output_tokens: 100, wall_clock_seconds: 10 }),
    record("b", "yeah", "passed", { seq: 2, tool_calls: 4, model_requests: 5, input_tokens: 1900, output_tokens: 100, wall_clock_seconds: 20 }),
    record("c", "yeah", "failed", { seq: 3, tool_calls: 4, model_requests: 5, input_tokens: 1900, output_tokens: 100, wall_clock_seconds: 300 }),
    record("a", "pi", "passed", { seq: 1, tool_calls: 1, model_requests: 1, input_tokens: 500, output_tokens: 50, wall_clock_seconds: 5 }),
    record("b", "pi", "passed", { seq: 2, tool_calls: 3, model_requests: 3, input_tokens: 1500, output_tokens: 50, wall_clock_seconds: 8 })
  ];
  const match = { yeah: { side: { harness: "yeah" } }, other: { side: { harness: "pi" } }, sameRun: false };
  const svg = B.svgCostStrips(records, match, "A note.");
  assert.equal(count(svg, '<circle class="bench-svg__dot'), 5 * 4, "a dot per task per panel");
  assert.equal(count(svg, 'class="bench-svg__median is-yeah'), 4, "a median per lane of Yeah");
  assert.equal(count(svg, 'class="bench-svg__median is-other'), 4, "and per lane of pi");
  assert.equal(count(svg, 'bench-svg__dot is-yeah bench-status-bg--failed'), 4, "a failed task wears its colour in every panel");
  assert.ok(svg.includes("median 20 s") && svg.includes("median 6.5 s"), "the medians of the seconds: the middle of 10, 20 and 300, and of 5 and 8");
  assert.ok(svg.includes("on a log scale"), "the seconds say they are on a log scale");
  assert.deepEqual(B.logTicks(5, 300), [10, 30, 100, 300], "the densest ladder of a decade that leaves at most four marks");
  assert.deepEqual(B.logTicks(6, 12), [7, 10], "and a narrow span keeps its neighbours");
  assert.equal(count(svg, 'class="bench-svg__dot is-yeah bench-svg__dot') + count(svg, 'class="bench-svg__dot is-yeah"'), 3 * 4 - 4, "a dot that passed wears only the colour of its harness");
  assert.ok(svg.includes("A note."), "the note travels with the picture");
  assert.equal(count(svg, "<tr>") - 1, 5, "a row per task in the table");
  const alone = B.svgCostStrips(records.filter((entry) => entry.harness === "yeah"), { yeah: { side: { harness: "yeah" } }, other: null, sameRun: false });
  assert.equal(count(alone, 'class="bench-svg__median'), 4, "a run Yeah made alone has its own lane and no other");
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
  const matrix = B.htmlMatrix(runs, tasks, recordsOf);
  assert.equal(count(matrix, "is-empty"), 1, "a run without a record of a task shows an empty cell");
  assert.equal(count(matrix, "bench-mx__date"), 1, "a spot run of one task is no column: it would be a column of empty cells");
  assert.equal(count(matrix, 'data-journal="20991231T235959Z|a|yeah"'), 1);
  assert.equal(count(matrix, 'data-journal="20991231T235959Z|a|pi"'), 1);
  assert.equal(count(matrix, "bench-mx__group"), 2, "the tasks stand under their categories");
  const pruned = B.htmlMatrix([Object.assign({}, runs[0], { journals: "pruned" })], tasks, recordsOf);
  assert.equal(count(pruned, "data-journal="), 0, "a run whose journals are gone opens nothing");
});

test("every figure says what it is and carries its numbers", () => {
  const runs = B.allRuns(index, history);
  const records = [record("a", "yeah", "passed"), record("b", "pi", "passed", { seq: 2 })];
  const match = B.matchUp(runs, "parity-set-v4");
  const figures = [
    B.svgHeadToHead(B.measureRows([match.yeah.side, match.other.side]), match), B.svgRadar(B.measureRows(readSides(sides)), "c", "u"),
    B.svgTaskDiff(B.taskDiff(records), { yeah: { side: { harness: "yeah" } }, other: { side: { harness: "pi" } }, sameRun: true }),
    B.svgRace(B.raceOf(records), "r"),
    B.svgCostStrips(records, { yeah: { side: { harness: "yeah" } }, other: { side: { harness: "pi" } }, sameRun: false })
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
  const match = B.matchUp(runs, "parity-set-v4");
  assert.ok(match.yeah, "Yeah has run on the standing set");
  assert.equal(match.yeah.run.source, "runner", "the page opens on a run of the runner");
  assert.ok(match.other, "a competitor has run on the standing set, and the page pairs it with Yeah");
  assert.equal(match.pool.length, runs.filter((run) => run.source === "runner" && run.set === match.set && run.model === match.model &&
    Math.max(...run.sides.map((side) => side.tasks)) >= match.yeah.side.tasks).length, "the pool is every full run of the standing set and its model");
  const rows = B.measureRows([match.yeah.side, match.other.side], match.pool);
  const bars = B.svgHeadToHead(rows, match);
  assert.equal(count(bars, '<rect class="bench-svg__hbar'), 12, "two bars per measure of the head to head");
  assert.ok(rows.every((row) => row.sides.every((side) => !side.wins || side.holds === side.holds)), "every tick says whether it holds");
  const left = read("history.json").runs.filter((run) => /MiniMax/i.test(run.model || ""));
  assert.ok(left.length >= 1 && left.every((run) => run.left), "the model of the pilot is marked as left in the data");
  const strip = B.htmlStrip(B.verdictOf(match));
  assert.ok(strip.includes(">" + match.yeah.side.passed + '<small> of ' + match.yeah.side.tasks + "</small>"), "the strip says what the index says");
  assert.ok(strip.includes(match.sameRun ? "Both harnesses ran in the same run" : "Measured in different runs"), "and whether the runs are one");
  const latest = B.latestWithRecords(runs);
  const records = read(latest.run + ".json").map((entry) => Object.assign({ run: latest.run }, entry));
  assert.doesNotThrow(() => {
    B.htmlRace(B.raceOf(records), latest);
    B.svgRace(B.raceOf(records), B.labelOfRun(latest));
    B.svgCostStrips(records, match);
    B.htmlCost({ sides: latest.sides });
    B.svgRadar(B.measureRows(latest.sides), "c", "u");
    B.htmlStrip(B.verdictOf(latest));
    B.svgTaskDiff(B.taskDiff(records, taskSetOrder()), { yeah: { side: { harness: "yeah" } }, other: match.other, sameRun: false });
    B.htmlCategories(B.categoryShares(records, read("tasks.json").categories));
    B.htmlRunTable(runs, match);
    B.htmlEarlier(runs, match);
  });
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

/* the page under a roof of its own: enough of a window for the boot to
 * run under Node, the files of the site standing where the page looks
 * for them.  The pure functions are held to what they say above; this
 * holds the wiring -- which function reads which -- to the same.  An
 * element asked for a descendant makes one, and what is drawn into the
 * descendant reads as drawn into the element, as in a document. */
function fakeWindow() {
  const nodes = {};
  const element = (key) => {
    const kids = {};
    const node = {
      key: key, textContent: "", open: false,
      setAttribute() {}, getAttribute() { return null; },
      appendChild() {}, addEventListener() {}, scrollIntoView() {},
      querySelector(selector) { return nodes[key + " " + selector] || (nodes[key + " " + selector] = kids[selector] = element(key + " " + selector)); },
      querySelectorAll() { return []; },
      classList: { toggle() {}, add() {}, remove() {} }
    };
    let own = "";
    Object.defineProperty(node, "innerHTML", {
      get() { return own + Object.keys(kids).map((selector) => kids[selector].innerHTML).join(""); },
      set(value) { own = String(value); }
    });
    return node;
  };
  const document = {
    getElementById(id) { return nodes[id] || (nodes[id] = element(id)); },
    querySelector(selector) { return nodes["? " + selector] || (nodes["? " + selector] = element(selector)); },
    querySelectorAll() { return []; },
    createElement(tag) { return element("new " + tag); },
    addEventListener() {}
  };
  return { document: document, nodes: nodes, location: { search: "", hash: "" }, history: { replaceState() {} }, addEventListener() {} };
}

/* a request that answers at once, from the directory of the page */
function fakeRequest() {
  this.open = function (method, url) { this.url = url; };
  this.send = () => {
    const file = path.join(root, "site/benchmark", this.url);
    const there = fs.existsSync(file) && fs.statSync(file).isFile();
    this.status = there ? 200 : 404;
    this.responseText = there ? fs.readFileSync(file, "utf8") : "";
    this.onload();
  };
}

const settle = () => new Promise((resolve) => setImmediate(resolve));

test("the page boots on the published data and draws the comparison in every window", async () => {
  const window = fakeWindow();
  const before = globalThis.XMLHttpRequest;
  globalThis.XMLHttpRequest = fakeRequest;
  try {
    B.boot(window);
    for (let round = 0; round < 40; round += 1) { await settle(); }
  } finally { globalThis.XMLHttpRequest = before; }
  const drawn = (id) => window.nodes[id].innerHTML;
  const everywhere = Object.values(window.nodes).map((node) => node.innerHTML).join("\n");
  assert.equal(everywhere.includes("The page could not draw"), false,
    "no window confesses a failure: " + ((everywhere.match(/The page could not draw[^<]*/) || [""])[0]));
  assert.equal(everywhere.includes("could not be read"), false, "the files were read");
  const runs = B.allRuns(read("index.json"), read("history.json"));
  const match = B.matchUp(runs, read("tasks.json").set);
  assert.ok(match.yeah && match.other && match.pool.length >= 1, "the published data holds a comparison");
  assert.equal(count(drawn("bench-head"), '<rect class="bench-svg__hbar'), 12, "the head to head has both sides");
  assert.ok(drawn("bench-head").includes(match.sameRun ? "Both ran in the same run" : "Measured in different runs"), "and says whether the runs are one");
  assert.equal(count(drawn("bench-runs-table"), "<tr>") - 1, match.pool.length, "the table of the standing set has a row per full run");
  assert.equal(count(drawn("bench-earlier"), "<tr>") - 1, runs.length - B.onStandingSet(runs, match).length,
    "the folded history is the rest of the runs, not all of them");
  assert.ok(drawn("bench-earlier").startsWith('<details class="bench-more bench-earlier"><summary>Earlier task sets and other models: '), "and it is folded");
  assert.equal(count(drawn("bench-race"), 'class="bench-race__lane"'), 2, "the race has the lane of Yeah and the lane of the competitor");
  assert.ok(count(drawn("bench-taskdiff"), 'class="bench-svg__diff') >= 1, "task by task has its bars");
  assert.ok(drawn("bench-cost").includes("<svg"), "the cost window has its picture");
  assert.ok(drawn("bench-matrix").includes('class="bench-mx__mark'), "the matrix has its marks");
  assert.ok(drawn("bench-journal").includes("bench-step"), "a journal is folded into steps");
  const panes = drawn("bench-sessions");
  assert.ok(panes.includes('data-pane="yeah"') && panes.includes('data-pane="' + match.other.side.harness + '"'),
    "the two harnesses sit side by side in the window of the sessions");
  assert.ok(drawn("bench-strip").includes("bench-metric__note"), "the strip names the run behind each number");
});

function taskSetOrder() {
  return read("tasks.json").tasks.map((task) => task.id);
}
