/* Yeah — the page of the benchmark.
 *
 * The page draws what the runner wrote and nothing else.  The exporter
 * (bench/export-site.el) fills site/benchmark/data/ from the records of
 * a run; this file reads those files back and draws them: the match-up of
 * the latest full run of each harness, every task, the race of each
 * harness from its own start, the cost of a task, the journals.  No chart library and
 * no network: every picture is an SVG string built here, in the tokens
 * of the frame, and every picture carries its own numbers as a table.
 *
 * The first part is pure: functions from data to strings, with no
 * document and no network, so that a check can run them under Node and
 * hold them to what they say.  The boot, at the end, is the only part
 * that touches the page. */

(function (root) {
  "use strict";

  var api = {};

  /* ------------------------------------------------------------ *
   * Text and numbers.
   * ------------------------------------------------------------ */

  function esc(text) {
    return String(text === undefined || text === null ? "" : text)
      .replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;").replace(/'/g, "&#39;");
  }

  function num(value, digits) {
    if (value === undefined || value === null || isNaN(value)) { return null; }
    var factor = Math.pow(10, digits === undefined ? 1 : digits);
    return Math.round(value * factor) / factor;
  }

  /* the same escape, named for the place it has: an attribute */
  function attr(text) { return esc(text); }

  /* Thousands grouped with a narrow no-break space, the way the site writes them. */
  function thin(value) {
    return String(value).replace(/\B(?=(\d{3})+(?!\d))/g, "\u202f");
  }

  function known(value) {
    return value !== undefined && value !== null && !isNaN(value);
  }

  function fmtInt(value) {
    return known(value) ? thin(Math.round(value)) : "—";
  }

  /* Thousands grouped like the site writes them; past ten thousand, in
   * kilos.  With digits, a number below ten thousand keeps that many
   * decimals, so that two means of tokens are not rounded into one. */
  function fmtK(value, digits) {
    if (!known(value)) { return "—"; }
    if (Math.abs(value) >= 1000000) { return num(value / 1000000, 2) + "M"; }
    if (Math.abs(value) >= 10000) { return num(value / 1000, 1) + "k"; }
    if (!digits) { return fmtInt(value); }
    var factor = Math.pow(10, digits);
    var scaled = Math.round(Math.abs(value) * factor);
    var whole = Math.floor(scaled / factor);
    var rest = scaled - whole * factor;
    return (value < 0 ? "-" : "") + thin(whole) + (rest ? "." + String(rest).padStart(digits, "0") : "");
  }

  function fmtSec(value) {
    if (!known(value)) { return "—"; }
    if (value < 10) { return num(value, 1) + " s"; }
    if (value < 60) { return num(value, 0) + " s"; }
    var minutes = Math.floor(value / 60);
    var seconds = Math.round(value - minutes * 60);
    if (seconds === 60) { minutes += 1; seconds = 0; }
    return seconds ? minutes + " m " + (seconds < 10 ? "0" : "") + seconds + " s" : minutes + " min";
  }

  function fmtMs(value) {
    if (!known(value)) { return "—"; }
    if (value < 1000) { return Math.round(value) + " ms"; }
    return fmtSec(value / 1000);
  }

  function fmtPct(share, digits) {
    if (!known(share)) { return "—"; }
    return num(share * 100, digits === undefined ? 0 : digits) + "%";
  }

  function fmtDate(iso) {
    if (!iso) { return "—"; }
    var match = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(iso));
    return match ? match[1] + "-" + match[2] + "-" + match[3] : String(iso);
  }

  function fmtClock(iso) {
    if (!iso) { return ""; }
    var match = /T(\d{2}):(\d{2})/.exec(String(iso));
    return match ? " " + match[1] + ":" + match[2] : "";
  }

  function fmtVersion(version) {
    if (!version) { return "version unknown"; }
    var text = String(version);
    return text.charAt(0) === "v" ? text : "v" + text;
  }

  function fmtBytes(chars) {
    if (!known(chars)) { return "—"; }
    if (chars < 1024) { return chars + " characters"; }
    if (chars < 1024 * 1024) { return num(chars / 1024, 1) + " KB"; }
    return num(chars / (1024 * 1024), 1) + " MB";
  }

  function median(values) {
    var sorted = values.filter(known).sort(function (a, b) { return a - b; });
    if (!sorted.length) { return null; }
    var mid = Math.floor(sorted.length / 2);
    return sorted.length % 2 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2;
  }

  function sum(values) {
    return values.reduce(function (a, b) { return a + (known(b) ? b : 0); }, 0);
  }

  /* ------------------------------------------------------------ *
   * The statuses, the harnesses.
   * ------------------------------------------------------------ */

  var STATUS = {
    "passed": { glyph: "✓", name: "passed" },
    "failed": { glyph: "✗", name: "failed" },
    "blocked": { glyph: "▣", name: "blocked" },
    "skipped": { glyph: "○", name: "skipped" },
    "not-available": { glyph: "–", name: "not available" }
  };

  function statusOf(status) {
    return STATUS[status] || { glyph: "?", name: String(status || "unknown") };
  }

  function ran(status) { return status === "passed" || status === "failed"; }

  function isYeah(harness) { return String(harness).toLowerCase() === "yeah"; }

  /* the class every mark of a harness wears: Yeah is the keyword, the
   * other is the builtin */
  function harnessClass(harness) { return isYeah(harness) ? "is-yeah" : "is-other"; }

  /* The order of the harnesses in every picture: Yeah first. */
  function harnessOrder(runs) {
    var seen = [];
    (runs || []).forEach(function (run) {
      (run.sides || []).forEach(function (side) {
        if (seen.indexOf(side.harness) < 0) { seen.push(side.harness); }
      });
    });
    return seen.filter(isYeah).concat(seen.filter(function (name) { return !isYeah(name); }));
  }

  function kindOfTool(tool) {
    var name = String(tool || "").toLowerCase();
    if (name === "read" || name === "job-read") { return "read"; }
    if (name === "bash" || name === "job-status") { return "bash"; }
    if (name === "write") { return "write"; }
    if (name === "edit") { return "edit"; }
    if (name === "grep" || name === "glob") { return "search"; }
    if (name === "finish") { return "finish"; }
    if (name === "introspect" || name === "elisp-check") { return "emacs"; }
    return "tool";
  }

  /* ------------------------------------------------------------ *
   * The model: what the exporter wrote, in one shape.
   * ------------------------------------------------------------ */

  function whenMs(value) {
    if (!value) { return null; }
    if (typeof value === "number") { return value; }
    /* the journal of Yeah writes +0000; the parser of the browser wants +00:00 */
    var ms = Date.parse(String(value).replace(/([+-]\d{2})(\d{2})$/, "$1:$2"));
    return isNaN(ms) ? null : ms;
  }

  function sideFromFields(name, f) {
    f = f || {};
    return {
      harness: name,
      model: f.model || null,
      journal: f.journal || null,
      transcripts: f.transcripts || 0,
      tasks: f.tasks || 0,
      passed: f.passed || 0,
      failed: f.failed || 0,
      blocked: f.blocked || 0,
      skipped: f.skipped || 0,
      notAvailable: f.not_available || 0,
      inputTokens: known(f.input_tokens) ? f.input_tokens : null,
      outputTokens: known(f.output_tokens) ? f.output_tokens : null,
      toolCalls: known(f.tool_calls) ? f.tool_calls : null,
      modelRequests: known(f.model_requests) ? f.model_requests : null,
      wallMedian: known(f.wall_clock_median) ? f.wall_clock_median : null,
      wallMedianPassed: known(f.wall_clock_median_passed) ? f.wall_clock_median_passed : null,
      wallTotal: known(f.wall_total) ? f.wall_total : null,
      shareMedian: known(f.result_share_median) ? f.result_share_median : null,
      /* The tokens of a side are known only when a journal was read:
       * zeros are what a harness without a journal is recorded with. */
      tokensKnown: f.tokens_known === undefined ? ((f.model_requests || 0) > 0) : !!f.tokens_known
    };
  }

  function fromIndex(entry) {
    var sides = (entry.sides || []).map(function (side) { return sideFromFields(side.harness, side); });
    if (!sides.length) {
      /* an entry of an older index: one side, under the flat fields */
      sides = (entry.harnesses || ["yeah"]).map(function (name) {
        return sideFromFields(name, {
          model: entry.model, tasks: entry.tasks, passed: entry.passed, failed: entry.failed,
          blocked: entry.blocked, skipped: entry.skipped, not_available: entry.other,
          input_tokens: entry.input_tokens, output_tokens: entry.output_tokens,
          tool_calls: entry.tool_calls, model_requests: entry.model_requests,
          wall_clock_median: entry.wall_clock_median
        });
      });
    }
    return {
      source: "runner",
      recordsKept: entry.journals !== "none",
      journals: entry.journals || null,
      run: entry.run,
      when: entry.started_at || entry.when,
      whenMs: whenMs(entry.started_at || entry.when),
      finished: entry.finished_at || null,
      set: entry.set || null,
      model: entry.model || null,
      yeahVersion: entry.yeah_version || null,
      yeahCommit: entry.yeah_commit || null,
      yeahDirty: !!entry.yeah_dirty,
      emacs: entry.emacs_version || null,
      header: !!entry.header,
      note: entry.note || null,
      compare: !!entry.compare,
      sides: sides
    };
  }

  function fromHistory(entry) {
    return {
      source: "history",
      recordsKept: false,
      journals: null,
      run: entry.run || null,
      when: entry.when || null,
      whenMs: whenMs(entry.when),
      whenPrecision: entry.when_precision || null,
      finished: null,
      set: entry.set || null,
      model: entry.model || null,
      yeahVersion: entry.yeah_version || null,
      yeahCommit: null,
      yeahDirty: false,
      emacs: null,
      header: false,
      note: entry.note || null,
      compare: !!entry.compare,
      /* the day the owner removed the provider of this model from Yeah */
      left: entry.left || null,
      losses: entry.losses || [],
      sourceText: entry.source || null,
      sides: (entry.sides || []).map(function (side) {
        var fields = {
          model: side.model, tasks: side.tasks, passed: side.passed, failed: side.failed,
          input_tokens: side.input_tokens, output_tokens: side.output_tokens,
          tool_calls: side.tool_calls, model_requests: side.model_requests,
          wall_clock_median: side.wall_clock_median, wall_total: side.wall_total,
          tokens_known: side.tokens_known
        };
        if (side.status_by_task) {
          fields.tasks = Object.keys(side.status_by_task).length;
          fields.passed = Object.keys(side.status_by_task).filter(function (task) {
            return side.status_by_task[task] === "passed";
          }).length;
        }
        return sideFromFields(side.harness, fields);
      })
    };
  }

  /* Every run the page knows, oldest first. */
  function allRuns(index, history) {
    var runs = (index || []).map(fromIndex).concat(((history || {}).runs || []).map(fromHistory));
    return runs.sort(function (a, b) {
      var ta = a.whenMs === null ? Infinity : a.whenMs;
      var tb = b.whenMs === null ? Infinity : b.whenMs;
      if (ta !== tb) { return ta - tb; }
      return String(a.run || "").localeCompare(String(b.run || ""));
    });
  }

  function sideOf(run, harness) {
    return (run.sides || []).filter(function (side) { return side.harness === harness; })[0] || null;
  }

  function yeahOf(run) {
    return (run.sides || []).filter(function (side) { return isYeah(side.harness); })[0] || null;
  }

  function competitorsOf(run) {
    return (run.sides || []).filter(function (side) { return !isYeah(side.harness); });
  }

  function labelOfRun(run) {
    if (!run.run) { return fmtDate(run.when) + " (id not kept)"; }
    return fmtDate(run.when) + fmtClock(run.when);
  }

  /* ------------------------------------------------------------ *
   * The glyphs: a status is a glyph before it is a colour, and a tool
   * has a face.  The icons are small SVGs on a 16-point grid, stroked
   * with the colour of their text.
   * ------------------------------------------------------------ */

  var ICONS = {
    read: '<path d="M4 2h5l3 3v9H4z"/><path d="M9 2v3h3"/>',
    bash: '<rect x="2" y="3" width="12" height="10" rx="1"/><path d="M4.5 6.5l2.5 2-2.5 2M8.5 10.5h3"/>',
    write: '<path d="M3 13.5h10"/><path d="M9.5 2.5l3 3-6 6-3.5.5.5-3.5z"/>',
    edit: '<path d="M3 13.5h10"/><path d="M8 4l3 3-5 5-3 .5.5-3z"/><path d="M11.5 2.5l2 2-1 1-2-2z"/>',
    search: '<circle cx="7" cy="7" r="4"/><path d="M10 10l3.5 3.5"/>',
    finish: '<path d="M4 14V2.5"/><path d="M4 3h8l-2 2.5 2 2.5H4"/>',
    emacs: '<circle cx="8" cy="8" r="6"/><path d="M8 7.5v4M8 4.8v.4"/>',
    tool: '<circle cx="8" cy="8" r="6"/><path d="M5.5 8h5M8 5.5v5"/>',
    reasoning: '<path d="M3 5.5a3 3 0 0 1 3-3h4a3 3 0 0 1 3 3v2.5a3 3 0 0 1-3 3H8l-3 3v-3a3 3 0 0 1-2-3z"/><path d="M5.5 6.5h5M5.5 8.5h3"/>',
    message: '<path d="M3 4.5a1.5 1.5 0 0 1 1.5-1.5h7A1.5 1.5 0 0 1 13 4.5v4a1.5 1.5 0 0 1-1.5 1.5H8l-3 3v-3H4.5A1.5 1.5 0 0 1 3 8.5z"/>',
    user: '<circle cx="8" cy="5.5" r="2.5"/><path d="M3 14a5 5 0 0 1 10 0"/>',
    shield: '<path d="M8 2l5 2v4c0 3-2 5-5 6-3-1-5-3-5-6V4z"/>',
    clock: '<circle cx="8" cy="8" r="6"/><path d="M8 4.5V8l2.5 1.5"/>',
    warning: '<path d="M8 2.5l6 11H2z"/><path d="M8 6.5v3.5M8 11.6v.4"/>',
    flag: '<path d="M4 14V2.5"/><path d="M4 3h8l-2 2.5 2 2.5H4"/>',
    download: '<path d="M8 2.5v8M4.5 7l3.5 3.5L11.5 7"/><path d="M3 13.5h10"/>',
    raw: '<path d="M5.5 4.5L2.5 8l3 3.5M10.5 4.5l3 3.5-3 3.5"/>'
  };

  function icon(name, cls) {
    var body = ICONS[name] || ICONS.tool;
    return '<svg class="bench-icon' + (cls ? " " + cls : "") + '" viewBox="0 0 16 16" width="16" height="16" aria-hidden="true" focusable="false">' +
      '<g fill="none" stroke="currentColor" stroke-width="1.3" stroke-linecap="round" stroke-linejoin="round">' + body + '</g></svg>';
  }

  function statusGlyph(status) {
    var info = statusOf(status);
    var key = String(status || "unknown").replace(/[^a-z-]/g, "");
    return '<span class="bench-status bench-status--' + attr(key) + '" role="img" aria-label="' + attr(info.name) + '" title="' + attr(info.name) + '">' +
      '<span aria-hidden="true">' + info.glyph + '</span></span>';
  }

  function legendStatuses() {
    return '<ul class="bench-legend">' + ["passed", "failed", "blocked", "skipped", "not-available"].map(function (status) {
      return '<li>' + statusGlyph(status) + ' ' + esc(statusOf(status).name) + '</li>';
    }).join("") + '</ul>';
  }

  function harnessTag(harness) {
    return '<span class="bench-harness ' + harnessClass(harness) + '">' + esc(harness) + '</span>';
  }

  /* ------------------------------------------------------------ *
   * The measures of a side.  One table drives two pictures: the bars
   * of the head to head, which show the numbers themselves, and the
   * dial, which puts each measure on the scale from 0 to 1 against the
   * better side.  A measure is "higher" when more is better and
   * "lower" when less is.  The wall clock is the runner's own, with or
   * without a journal; the tools, the requests and the tokens are read
   * from the journal of the side, and a side without one says so.
   * ------------------------------------------------------------ */

  var MEASURES = [
    { id: "solved", short: "solved", label: "tasks passed", unit: "of the set", better: "higher", needs: "nothing",
      value: function (side) { return side.tasks ? side.passed : null; },
      fmt: function (value) { return String(value); },
      show: function (side) { return side.passed + " of " + side.tasks; },
      brief: function (side) { return String(side.passed); } },
    { id: "seconds", short: "speed", label: "seconds per passed task", unit: "median", better: "lower", needs: "nothing",
      value: function (side) { return side.wallMedianPassed; },
      fmt: function (value, extra) { return extra ? num(value, extra) + " s" : fmtSec(value); },
      show: function (side, extra) { return this.fmt(side.wallMedianPassed, extra) + " median"; },
      brief: function (side, extra) { return this.fmt(side.wallMedianPassed, extra); } },
    { id: "tools", short: "few tools", label: "tool calls per passed task", unit: "mean", better: "lower", needs: "journal",
      value: function (side) { return side.passed && known(side.toolCalls) ? side.toolCalls / side.passed : null; },
      fmt: function (value, extra) { return num(value, 1 + (extra || 0)); },
      show: function (side, extra) { return this.fmt(side.toolCalls / side.passed, extra) + " calls"; },
      brief: function (side, extra) { return this.fmt(side.toolCalls / side.passed, extra); } },
    { id: "requests", short: "few requests", label: "model requests per passed task", unit: "mean", better: "lower", needs: "journal",
      value: function (side) { return side.passed && known(side.modelRequests) ? side.modelRequests / side.passed : null; },
      fmt: function (value, extra) { return num(value, 1 + (extra || 0)); },
      show: function (side, extra) { return this.fmt(side.modelRequests / side.passed, extra) + " requests"; },
      brief: function (side, extra) { return this.fmt(side.modelRequests / side.passed, extra); } },
    { id: "tokensIn", short: "few tokens in", label: "input tokens per passed task", unit: "mean", better: "lower", needs: "journal",
      value: function (side) { return side.passed && known(side.inputTokens) ? side.inputTokens / side.passed : null; },
      fmt: function (value, extra) { return fmtK(value, extra); },
      show: function (side, extra) { return this.fmt(side.inputTokens / side.passed, extra) + " tokens"; },
      brief: function (side, extra) { return this.fmt(side.inputTokens / side.passed, extra); } },
    { id: "tokensOut", short: "few tokens out", label: "output tokens per passed task", unit: "mean", better: "lower", needs: "journal",
      value: function (side) { return side.passed && known(side.outputTokens) ? side.outputTokens / side.passed : null; },
      fmt: function (value, extra) { return fmtK(value, extra); },
      show: function (side, extra) { return this.fmt(side.outputTokens / side.passed, extra) + " tokens"; },
      brief: function (side, extra) { return this.fmt(side.outputTokens / side.passed, extra); } }
  ];

  /* a side whose journal the runner read has numbers for the tokens;
   * one without a journal is recorded with zeros, which say nothing */
  function measured(side) {
    return side.tokensKnown === true || (!side.tokensKnown && (side.modelRequests || 0) > 0);
  }

  /* The measures of the sides, one row per measure.  Each side carries
   * its number, whether it is the better side of the latest runs, and
   * -- when the pool of the full runs on the same set and model is
   * given -- what the same harness wrote in every run of that pool,
   * the latest first.  A number of one run says little beside a
   * number of another run: the spread says how far each harness moved
   * between its own runs, and a lead holds only when every run of the
   * one beat every run of the other. */
  function measureRows(sides, pool) {
    sides = sides || [];
    return MEASURES.map(function (measure) {
      var read = function (side) {
        if (!side || (measure.needs === "journal" && !measured(side))) { return null; }
        return measure.value(side);
      };
      var values = sides.map(read);
      var history = sides.map(function (side) {
        if (!side || !pool || !pool.length) { return []; }
        return pool.map(function (run) {
          var other = sideOf(run, side.harness);
          return other ? read(other) : null;
        }).filter(function (value) { return known(value); });
      });
      var present = values.filter(function (value) { return known(value) && value > 0; });
      var best = present.length ? (measure.better === "higher" ? Math.max.apply(null, present) : Math.min.apply(null, present)) : null;
      /* a tick only where the sides differ: a tie is a tie */
      var differs = present.some(function (value) { return value !== present[0]; });
      /* the widest number of the row, the latest runs and their spreads together: it fixes the length of every bar */
      var most = Math.max.apply(null, present.concat(history.map(function (list) {
        return list.length ? Math.max.apply(null, list) : null;
      }).filter(known)).concat([0]));
      var beats = function (a, b) { return measure.better === "higher" ? a > b : a < b; };
      /* two numbers of the row that round into one word are written with
       * more decimals, up to two: a tick beside two equal words says
       * nothing */
      var numbers = Array.from(new Set(present.concat(history.map(function (list) {
        return list.length ? [Math.min.apply(null, list), Math.max.apply(null, list)] : [];
      }).reduce(function (flat, pair) { return flat.concat(pair); }, []))));
      var extra = 0;
      while (extra < 2 && new Set(numbers.map(function (value) { return measure.fmt(value, extra); })).size < numbers.length) { extra += 1; }
      var row = {
        id: measure.id,
        short: measure.short,
        label: measure.label,
        unit: measure.unit,
        better: measure.better,
        fmt: function (value) { return measure.fmt(value, extra); },
        extra: extra,
        most: most,
        sides: sides.map(function (side, index) {
          var value = values[index];
          var runs = history[index].length;
          return {
            harness: side.harness,
            value: value,
            shown: known(value) ? measure.show(side, extra) : (measure.needs === "journal" ? "no journal" : "nothing passed"),
            brief: known(value) ? measure.brief(side, extra) : "—",
            wins: known(value) && known(best) && differs && value === best,
            holds: false,
            runs: runs,
            range: runs > 1 ? { min: Math.min.apply(null, history[index]), max: Math.max.apply(null, history[index]), runs: runs } : null,
            scale: known(value) && known(best) && value > 0 ? Math.min(1, measure.better === "higher" ? value / best : best / value) : null
          };
        })
      };
      row.sides.forEach(function (side, index) {
        if (!side.wins) { return; }
        var mine = history[index].length ? history[index] : [values[index]];
        var rivals = [];
        row.sides.forEach(function (other, at) { if (at !== index && known(values[at])) { rivals.push(at); } });
        row.holds = rivals.length > 0 && rivals.every(function (at) {
          var theirs = history[at].length ? history[at] : [values[at]];
          return theirs.every(function (value) { return mine.every(function (own) { return beats(own, value); }); });
        });
        side.holds = row.holds;
      });
      return row;
    });
  }

  /* ------------------------------------------------------------ *
   * The categories of the task set.
   * ------------------------------------------------------------ */

  var CATEGORY_LABELS = {
    read: "reading", command: "commands", edit: "code", docs: "docs & context",
    emacs: "Emacs", skill: "a skill", language: "language"
  };

  function categoryLabel(category) { return CATEGORY_LABELS[category] || String(category || "—"); }

  /* Per category of one run: what each harness did with its tasks. */
  function categoryShares(records, categories) {
    var harnesses = [];
    (records || []).forEach(function (record) {
      if (harnesses.indexOf(record.harness) < 0) { harnesses.push(record.harness); }
    });
    harnesses = harnesses.filter(isYeah).concat(harnesses.filter(function (name) { return !isYeah(name); }));
    return (categories || []).map(function (category) {
      return {
        category: category,
        label: categoryLabel(category),
        sides: harnesses.map(function (harness) {
          var mine = (records || []).filter(function (record) {
            return record.category === category && record.harness === harness;
          });
          var measured = mine.filter(function (record) { return ran(record.status); });
          var passed = mine.filter(function (record) { return record.status === "passed"; });
          return {
            harness: harness,
            tasks: mine.length,
            ran: measured.length,
            passed: passed.length,
            share: measured.length ? passed.length / measured.length : null
          };
        })
      };
    });
  }

  function categorySummary(shares) {
    return shares.map(function (line) {
      return line.label + " (" + line.sides.map(function (side) {
        return side.harness + " " + side.passed + " of " + side.ran;
      }).join(", ") + ")";
    }).join("; ");
  }

  /* ------------------------------------------------------------ *
   * The race: every task of each harness on a line of time.
   *
   * The instants come from the records (started_at, wave i250).  A run
   * older than the instants is placed by the sum of its wall clocks in
   * the order the runner wrote the records -- an approximation, and the
   * picture says so.  A lane is one harness in one run, and every lane
   * counts from the first task of its own run: when the two harnesses ran
   * in different runs there is no common zero, and even in one run the
   * runner starts the second harness after the first -- a shared zero
   * would only shift the lane of the competitor by the length of the
   * lane of Yeah.
   * ------------------------------------------------------------ */

  function raceOf(records) {
    var rows = (records || []).slice().sort(function (a, b) { return (a.seq || 0) - (b.seq || 0); });
    var lanes = {};
    rows.forEach(function (record) {
      if (!lanes[record.harness]) {
        /* a lane is one harness in one run; when the newest run of Yeah
         * ran alone, the competitor keeps the lane of its own latest run,
         * and the lane says so */
        lanes[record.harness] = { harness: record.harness, run: record.run || null, tasks: [], elapsed: 0, passed: 0,
          instants: [], offsets: 0 };
      }
      lanes[record.harness].instants.push(whenMs(record.started_at));
    });
    /* every task of a lane carries its instant, or the run kept none:
     * then the bars are placed by the sum of the wall clocks */
    var timed = rows.length > 0 && rows.every(function (record) { return whenMs(record.started_at) !== null; });
    rows.forEach(function (record) {
      var lane = lanes[record.harness];
      var start = timed ? Math.min.apply(null, lane.instants) : null;
      var t0 = timed ? (whenMs(record.started_at) - start) / 1000 : lane.offsets;
      var wall = known(record.wall_clock_seconds) ? record.wall_clock_seconds : 0;
      var task = { task: record.task, title: record.title || record.task, status: record.status, t0: t0, t1: t0 + wall, wall: wall };
      lane.tasks.push(task);
      lane.elapsed = Math.max(lane.elapsed, task.t1);
      if (record.status === "passed") { lane.passed += 1; }
      if (!timed) { lane.offsets = task.t1; }
    });
    var order = Object.keys(lanes).filter(isYeah).concat(Object.keys(lanes).filter(function (name) { return !isYeah(name); }));
    return {
      timed: timed,
      span: Math.max.apply(null, order.map(function (name) { return lanes[name].elapsed; }).concat([0])),
      lanes: order.map(function (name) { return lanes[name]; })
    };
  }

  /* A step chart earns its place when a line leaves the top: a failure
   * or a side that passed fewer tasks.  Where every side passed
   * everything, the lines would be one line on the border. */
  function raceHasStory(race) {
    return (race.lanes || []).some(function (lane) { return lane.passed < lane.tasks.length; });
  }

  /* The cumulative line of a lane: the tasks passed by the second t. */
  function cumulative(lane) {
    var points = [{ t: 0, passed: 0 }];
    var done = lane.tasks.slice().sort(function (a, b) { return a.t1 - b.t1; });
    var passed = 0;
    done.forEach(function (task) {
      if (task.status === "passed") { passed += 1; }
      points.push({ t: task.t1, passed: passed, task: task.task });
    });
    return points;
  }

  /* ------------------------------------------------------------ *
   * The pictures.  Every one is a string of SVG on a viewBox, so that
   * it scales with the column and prints; the colours are classes, so
   * that the two themes of the frame colour them.
   * ------------------------------------------------------------ */

  function svgOpen(width, height, label) {
    return '<svg class="bench-svg" viewBox="0 0 ' + width + " " + height +
      '" preserveAspectRatio="xMidYMid meet" role="img" aria-label="' + attr(label) + '">';
  }

  function svgText(x, y, text, cls, anchor, transform) {
    return '<text class="bench-svg__text' + (cls ? " " + cls : "") + '" x="' + num(x, 1) + '" y="' + num(y, 1) + '"' +
      (anchor ? ' text-anchor="' + anchor + '"' : "") + (transform ? ' transform="' + transform + '"' : "") + ">" +
      esc(text) + "</text>";
  }

  function svgLine(x1, y1, x2, y2, cls) {
    return '<line class="' + cls + '" x1="' + num(x1, 1) + '" y1="' + num(y1, 1) + '" x2="' + num(x2, 1) + '" y2="' + num(y2, 1) + '"/>';
  }

  /* A figure: the picture, its caption, and the numbers it stands on. */
  function figure(label, body, caption, table, note) {
    return '<figure class="bench-fig">' + body +
      '<figcaption class="bench-fig__caption">' + esc(caption) +
      (note ? ' <span class="bench-fig__note">' + esc(note) + "</span>" : "") + "</figcaption>" +
      (table ? '<details class="bench-data"><summary>The numbers behind this picture</summary>' + table + "</details>" : "") +
      "</figure>";
  }

  function tableOf(head, rows) {
    return '<div class="ref-table-wrap"><table class="ref-table bench-table"><thead><tr>' +
      head.map(function (cell) { return "<th scope=\"col\">" + esc(cell) + "</th>"; }).join("") +
      "</tr></thead><tbody>" +
      rows.map(function (row) {
        return "<tr>" + row.map(function (cell, index) {
          return index === 0 ? '<th scope="row">' + esc(cell) + "</th>" : "<td>" + esc(cell) + "</td>";
        }).join("") + "</tr>";
      }).join("") + "</tbody></table></div>";
  }

  /* ------------------------------------------------------------ *
   * The match-up: the latest full run of each harness on one task
   * set and one model.  When both ran in the same run, the pair is
   * that run.  When the newest run of Yeah ran alone, the competitor
   * keeps its own latest run on the same set and model, and the page
   * says that the two were measured in different runs: a comparison is
   * never invented, and a competitor that already ran is not hidden
   * because Yeah ran once more without it.
   * ------------------------------------------------------------ */

  function taskCount(run) {
    return Math.max.apply(null, (run.sides || []).map(function (side) { return side.tasks || 0; }).concat([0]));
  }

  function matchUp(runs, set, model) {
    var pool = (runs || []).filter(function (run) {
      return run.source === "runner" && run.run && (!set || run.set === set) && (!model || run.model === model);
    });
    var fullestOf = function (candidates) {
      return Math.max.apply(null, candidates.map(taskCount).concat([0]));
    };
    var latestOf = function (candidates, harness, fullest) {
      for (var index = candidates.length - 1; index >= 0; index -= 1) {
        var side = sideOf(candidates[index], harness);
        if (side && fullest > 0 && side.tasks >= fullest) { return { run: candidates[index], side: side }; }
      }
      return null;
    };
    var yeah = latestOf(pool, "yeah", fullestOf(pool));
    /* the competitor is read on the model Yeah ran on: no comparison
     * mixes models */
    var same = yeah ? pool.filter(function (run) { return run.model === yeah.run.model; }) : pool;
    var fullest = fullestOf(same);
    var names = harnessOrder(same).filter(function (name) { return !isYeah(name); });
    var other = names.length ? latestOf(same, names[0], fullest) : null;
    return {
      set: set || (yeah ? yeah.run.set : null),
      model: model || (yeah ? yeah.run.model : null),
      yeah: yeah,
      other: other,
      sameRun: !!(yeah && other && yeah.run.run === other.run.run),
      /* every full run on this set and this model, the latest first:
       * the runs a number of the page is read against */
      pool: same.filter(function (run) { return fullest > 0 && taskCount(run) >= fullest; }).reverse()
    };
  }

  /* The latest run that measured the whole of its set: the one the
   * race and the journals open on.  A spot run of one task is a record
   * too, and it is not what a reader opens on. */
  function latestWithRecords(runs) {
    var fullest = {};
    runs.forEach(function (run) {
      if (run.source !== "runner") { return; }
      fullest[run.set || ""] = Math.max(fullest[run.set || ""] || 0, taskCount(run));
    });
    for (var index = runs.length - 1; index >= 0; index -= 1) {
      var run = runs[index];
      if (run.source === "runner" && run.run && run.sides.length && taskCount(run) >= fullest[run.set || ""]) {
        return run;
      }
    }
    return runs.filter(function (candidate) { return candidate.source === "runner"; }).pop() || runs[runs.length - 1] || null;
  }

  /* ---- the head to head: the numbers themselves, side by side ---- */

  function svgHeadToHead(rows, match) {
    var width = 1000, left = 250, top = 44;
    var plot = 400;                   /* the bars */
    var numberX = left + plot + 14;   /* the number of the latest run */
    var rangeX = numberX + 136;       /* the tick, and the spread over the runs */
    var sides = rows.length ? rows[0].sides : [];
    var rowHeight = 44 + sides.length * 40;
    var height = top + rows.length * rowHeight + 12;
    var runsWord = function (count) { return count + (count === 1 ? " run" : " runs"); };
    var summary = rows.map(function (row) {
      return row.label + ": " + row.sides.map(function (side) { return side.harness + " " + side.shown; }).join(", ");
    }).join("; ");
    var counted = sides.filter(function (side) { return side.runs > 1; });
    var ticks = rows.filter(function (row) { return row.sides.some(function (side) { return side.wins; }); });
    var soft = rows.some(function (row) { return row.sides.some(function (side) { return side.wins && !side.holds; }); });
    var parts = [];
    parts.push(svgOpen(width, height, "Head to head on " + (match.set || "the standing set") + ". " + summary +
      (counted.length ? ". Under each bar, the spread of the same harness over its full runs on this set (" +
        sides.map(function (side) { return side.harness + ": " + runsWord(side.runs); }).join(", ") +
        "); the numbers of every spread are in the table of the picture." : "")));
    sides.forEach(function (side, at) {
      parts.push(svgText(numberX, top - 26 + at * 20, side.harness, "bench-svg__head " + harnessClass(side.harness), "start"));
      if (side.runs) {
        parts.push(svgText(rangeX, top - 26 + at * 20, runsWord(side.runs) + " on this set", "bench-svg__head bench-svg__head--dim", "start"));
      }
    });
    rows.forEach(function (row, index) {
      var y = top + index * rowHeight;
      var most = row.most > 0 ? row.most : 1;
      parts.push(svgText(left - 16, y + 26, row.label, "bench-svg__label", "end"));
      parts.push(svgText(left - 16, y + 43, row.unit, "bench-svg__scale", "end"));
      /* a tie is drawn as one: both bars solid, no tick */
      var tie = row.sides.length > 1 && row.sides.every(function (side) { return known(side.value); }) &&
        !row.sides.some(function (side) { return side.wins; });
      row.sides.forEach(function (side, at) {
        var base = y + at * 40;
        var barY = base + 6;
        var length = known(side.value) ? side.value / most * plot : 0;
        parts.push('<rect class="bench-svg__hbar ' + harnessClass(side.harness) + (side.wins ? " is-best" : "") + (tie ? " is-tie" : "") +
          (known(side.value) ? "" : " is-missing") + '" x="' + left + '" y="' + barY + '" width="' +
          num(known(side.value) ? Math.max(length, 2) : 0, 1) + '" height="15" rx="2"><title>' +
          attr(side.harness + " — " + row.label + ": " + side.shown + " (the latest full run)") + "</title></rect>");
        parts.push(svgText(numberX, barY + 12, side.shown, "bench-svg__text" + (side.wins ? " " + harnessClass(side.harness) + " is-best" : ""), "start"));
        if (side.range) {
          var x1 = left + side.range.min / most * plot, x2 = left + side.range.max / most * plot;
          var ry = base + 30;
          parts.push('<g class="bench-svg__range ' + harnessClass(side.harness) + '"><line x1="' + num(x1, 1) + '" y1="' + ry + '" x2="' +
            num(x2, 1) + '" y2="' + ry + '"/><line x1="' + num(x1, 1) + '" y1="' + (ry - 4) + '" x2="' + num(x1, 1) + '" y2="' + (ry + 4) +
            '"/><line x1="' + num(x2, 1) + '" y1="' + (ry - 4) + '" x2="' + num(x2, 1) + '" y2="' + (ry + 4) + '"/><title>' +
            attr(side.harness + " — " + row.label + ": from " + row.fmt(side.range.min) + " to " + row.fmt(side.range.max) + " over " +
              side.range.runs + " full runs on this set") + "</title></g>");
          parts.push(svgText(rangeX, ry + 4, runsWord(side.range.runs) + " · " + row.fmt(side.range.min) + "–" + row.fmt(side.range.max),
            "bench-svg__scale", "start"));
        } else if (side.runs === 1 && known(side.value)) {
          parts.push(svgText(rangeX, base + 34, "1 run", "bench-svg__scale", "start"));
        }
        if (side.wins) {
          parts.push('<text class="bench-svg__best' + (side.holds ? "" : " is-soft") + '" x="' + (rangeX - 12) + '" y="' + (barY + 13) +
            '" text-anchor="end"><title>' + attr(side.holds ? "the better side, on every pair of the runs" :
              "the better side of the latest runs; the runs of the two overlap") + "</title>✓</text>");
        }
      });
      if (index < rows.length - 1) { parts.push(svgLine(0, y + rowHeight - 6, width - 20, y + rowHeight - 6, "bench-svg__grid")); }
    });
    parts.push("</svg>");
    return figure("head", '<div class="bench-svg-wrap">' + parts.join("") + "</div>",
      "The latest full run of each harness on " + (match.set || "the standing set") + ", " + (match.model || "model not named") + ". " +
      (match.sameRun ? "Both ran in the same run." : "Measured in different runs: " + match.yeah.side.harness + " on " + labelOfRun(match.yeah.run) +
        ", " + match.other.side.harness + " on " + labelOfRun(match.other.run) + ".") +
      " A tick marks the better side of a measure; a measure with a number on both sides and no tick is a tie." +
      (counted.length ? " The line under a bar is where the same harness landed across its runs on this set; the count of runs stands beside it" + (soft ? "; a pale tick is a lead that the runs of the two do not keep apart." :
          (ticks.length ? "; every tick holds on every pair of the runs." : ".")) : ""),
      tableOf(["Measure"].concat(sides.map(function (side) { return side.harness; })),
        rows.map(function (row) {
          return [row.label + " (" + row.unit + ")"].concat(row.sides.map(function (side) {
            if (!known(side.value)) { return side.shown; }
            var text = side.shown;
            if (side.range) { text += "; from " + row.fmt(side.range.min) + " to " + row.fmt(side.range.max) + " over " + runsWord(side.range.runs); }
            if (side.wins) { text += "; " + (side.holds ? "the better side on every pair of the runs" : "the better side of the latest runs, inside the spread of the runs"); }
            return text;
          }));
        })));
  }

  /* ---- task by task: who was faster ---- */

  /* Pair every task as the two harnesses met it: Yeah in its run, the
   * competitor in its own latest run when it did not run in the same
   * one.  The gap is positive when Yeah was the faster side. */
  function taskDiff(records, order) {
    var byTask = {};
    (records || []).forEach(function (record) {
      if (!byTask[record.task]) { byTask[record.task] = { task: record.task, title: record.title || record.task, category: record.category }; }
      var entry = byTask[record.task];
      var key = isYeah(record.harness) ? "yeah" : "other";
      if (!entry[key]) { entry[key] = record; }
    });
    var rows = Object.keys(byTask).map(function (task) { return byTask[task]; });
    if (order && order.length) {
      rows.sort(function (a, b) { return order.indexOf(a.task) - order.indexOf(b.task); });
    }
    rows.forEach(function (row) {
      row.gap = row.yeah && row.other && known(row.yeah.wall_clock_seconds) && known(row.other.wall_clock_seconds)
        ? row.other.wall_clock_seconds - row.yeah.wall_clock_seconds : null;
    });
    return rows;
  }

  function svgTaskDiff(rows, match) {
    var ordered = rows.slice().sort(function (a, b) { return (b.gap || 0) - (a.gap || 0); });
    var width = 1000, left = 310, right = 230, top = 66, rowHeight = 23;
    var half = (width - left - right) / 2;
    var middle = left + half;
    var most = Math.max.apply(null, rows.map(function (row) { return known(row.gap) ? Math.abs(row.gap) : 0; }).concat([1]));
    var height = top + rows.length * rowHeight + 12;
    var yeah = match.yeah ? match.yeah.side.harness : "yeah";
    var other = match.other ? match.other.side.harness : "the other";
    var faster = rows.filter(function (row) { return known(row.gap) && row.gap > 0.5; }).length;
    var slower = rows.filter(function (row) { return known(row.gap) && row.gap < -0.5; }).length;
    var ends = ordered.filter(function (row) { return known(row.gap); });
    var widest = ends.length ? ends.reduce(function (a, b) { return Math.abs(a.gap) >= Math.abs(b.gap) ? a : b; }) : null;
    var summary = yeah + " is the faster side on " + faster + " of " + rows.length + " tasks and " + other + " on " + slower +
      (widest ? "; the widest gap is " + fmtSec(Math.abs(widest.gap)) + " on " + widest.title + ", in favour of " + (widest.gap > 0 ? yeah : other) : "") + ".";
    var parts = [];
    parts.push(svgOpen(width, height, "Who was faster, task by task. " + summary));
    parts.push(svgText(middle - 10, top - 46, "← " + yeah + " faster", "bench-svg__head " + harnessClass(yeah), "end"));
    parts.push(svgText(middle + 10, top - 46, other + " faster →", "bench-svg__head " + harnessClass(other), "start"));
    parts.push(svgText(width / 2, top - 26, summary, "bench-svg__text", "middle"));
    parts.push(svgLine(middle, top - 12, middle, height - 10, "bench-svg__spoke"));
    ordered.forEach(function (row, index) {
      var y = top + index * rowHeight;
      var gap = known(row.gap) ? row.gap : 0;
      var length = Math.min(half, Math.abs(gap) / most * half);
      var glyphs = (row.yeah ? statusOf(row.yeah.status).glyph + " " : "") + (row.other ? statusOf(row.other.status).glyph + " " : "");
      parts.push(svgText(left - 16, y + 15, glyphs + row.title, "bench-svg__text bench-svg__row", "end"));
      if (known(row.gap) && Math.abs(gap) >= 0.5) {
        var x = gap > 0 ? middle - Math.max(length, 1.5) : middle;
        parts.push('<rect class="bench-svg__diff ' + (gap > 0 ? "is-yeah" : "is-other") + '" x="' + num(x, 1) + '" y="' + (y + 3) +
          '" width="' + num(Math.max(length, 1.5), 1) + '" height="12" rx="2"><title>' +
          attr(row.title + ": Yeah " + fmtSec(row.yeah.wall_clock_seconds) + ", " + other + " " + fmtSec(row.other.wall_clock_seconds) +
            "; " + (gap > 0 ? yeah : other) + " faster by " + fmtSec(Math.abs(gap))) + "</title></rect>");
      }
      parts.push(svgText(width - 16, y + 15,
        (row.yeah ? fmtSec(row.yeah.wall_clock_seconds) : "—") + " · " + (row.other ? fmtSec(row.other.wall_clock_seconds) : "—"),
        "bench-svg__scale", "end"));
    });
    parts.push("</svg>");
    return figure("diff", '<div class="bench-svg-wrap">' + parts.join("") + "</div>",
      "Who was faster on each task: the seconds of the wall clock of each harness, " + yeah + " on the left of the line and " + other +
      " on the right" + (match.sameRun ? ", in the same run." : ", each in its own latest run.") +
      " A bar is the difference; the seconds of both sides stand at the end of the row.",
      tableOf(["Task", yeah + ": status, seconds", other + ": status, seconds", "The faster side, by"],
        ordered.map(function (row) {
          return [row.title,
            row.yeah ? statusOf(row.yeah.status).name + ", " + fmtSec(row.yeah.wall_clock_seconds) : "—",
            row.other ? statusOf(row.other.status).name + ", " + fmtSec(row.other.wall_clock_seconds) : "—",
            known(row.gap) ? (Math.abs(row.gap) < 0.5 ? "a tie" : (row.gap > 0 ? yeah : other) + ", by " + fmtSec(Math.abs(row.gap))) : "—"];
        })));
  }

  /* ---- the categories: a chart only where there is something to see ---- */

  function htmlCategories(shares) {
    if (!shares.length) { return ""; }
    var who = shares[0].sides.map(function (side) { return side.harness; });
    var allPassed = shares.every(function (line) {
      return line.sides.length && line.sides.every(function (side) { return side.ran > 0 && side.passed === side.ran; });
    });
    if (allPassed && who.length >= 2) {
      return '<p class="prose bench-dim">By category: ' + who.join(" and ") + " passed every task of every category of " +
        shares.map(function (line) { return line.label; }).join(", ") + ". A chart of it would be a full circle.</p>";
    }
    return '<p class="prose">By category:</p>' + tableOf(["Category"].concat(who).concat(["Tasks"]),
      shares.map(function (line) {
        return [line.label].concat(line.sides.map(function (side) {
          return side.passed + " passed of " + side.ran + " run";
        })).concat([String(line.sides.length ? line.sides[0].tasks : 0)]);
      }));
  }

  /* ---- every run on the standing set, and the rest of the history ---- */

  function onStandingSet(runs, match) {
    return (runs || []).filter(function (run) {
      return run.source === "runner" && run.run && run.set === match.set && run.model === match.model;
    });
  }

  /* the runs of the standing set and its model, one row per full run:
   * what each harness did, and which run the page reads */
  function htmlRunTable(runs, match) {
    var onSet = onStandingSet(runs, match);
    if (!onSet.length) { return ""; }
    var otherName = match.other ? match.other.side.harness : null;
    var fullest = match.yeah ? match.yeah.side.tasks : 0;
    var full = onSet.filter(function (run) { return taskCount(run) >= fullest; }).reverse();
    var short = onSet.filter(function (run) { return taskCount(run) < fullest; }).reverse();
    var seconds = function (side) { return side && known(side.wallMedianPassed) ? fmtSec(side.wallMedianPassed) : "—"; };
    var tokens = function (side) {
      return side && side.passed && measured(side) ? fmtK(((side.inputTokens || 0) + (side.outputTokens || 0)) / side.passed) : "—";
    };
    var columns = [
      { head: "Run", cell: function (run) { return labelOfRun(run); } },
      { head: "Yeah passed", cell: function (run) { var side = yeahOf(run); return side ? side.passed + " of " + side.tasks : "—"; } },
      { head: "Yeah: s / task", cell: function (run) { return seconds(yeahOf(run)); } },
      { head: "Yeah: tokens / task", cell: function (run) { return tokens(yeahOf(run)); } }
    ];
    if (otherName) {
      columns.push(
        { head: otherName + " passed",
          cell: function (run) { var side = sideOf(run, otherName); return side ? side.passed + " of " + side.tasks : "ran alone"; } },
        { head: otherName + ": s / task", cell: function (run) { return seconds(sideOf(run, otherName)); } },
        { head: otherName + ": tokens / task", cell: function (run) { return tokens(sideOf(run, otherName)); } });
    }
    columns.push({ head: "Read on this page", cell: function (run) {
      var roles = [];
      if (match.yeah && run.run === match.yeah.run.run) { roles.push("the latest run of Yeah"); }
      if (match.other && otherName && run.run === match.other.run.run) { roles.push("the latest run of " + otherName); }
      return roles.length ? roles.join("; ") : "—";
    } });
    var rows = full.map(function (run) { return columns.map(function (column) { return column.cell(run); }); });
    var together = full.filter(function (run) { return otherName && sideOf(run, otherName); });
    var lead = "";
    if (together.length >= 2) {
      var totals = ["yeah", otherName].map(function (name) {
        var sides = together.map(function (run) { return sideOf(run, name); });
        return harnessTag(name) + " " + sum(sides.map(function (side) { return side.passed; })) + " of " +
          sum(sides.map(function (side) { return side.tasks; })) + ", median " + fmtSec(median(sides.map(function (side) { return side.wallMedianPassed; }))) +
          " per passed task";
      });
      lead = '<p class="prose">The ' + together.length + " runs in which both ran, taken together: " + totals.join(" against ") + ".</p>";
    }
    return '<div class="bench-runtable">' + lead +
      '<p class="bench-dim">s / task: the median seconds of a passed task; tokens / task: the mean of the tokens a passed task spent.</p>' +
      tableOf(columns.map(function (column) { return column.head; }), rows) +
      (short.length ? '<p class="bench-dim">Short runs on this set, not in the table: ' +
        short.map(function (run) { return labelOfRun(run) + " (" + taskCount(run) + (taskCount(run) === 1 ? " task)" : " tasks)"); }).join(", ") + ".</p>" : "") +
      "</div>";
  }

  function htmlEarlier(runs, match) {
    var standing = onStandingSet(runs, match);
    var rest = runs.filter(function (run) { return standing.indexOf(run) < 0; }).reverse();
    if (!rest.length) { return ""; }
    var left = rest.some(function (run) { return run.left; });
    return '<details class="bench-more bench-earlier"><summary>Earlier task sets and other models: ' + rest.length +
      " runs before the standing set</summary>" +
      '<p class="prose bench-dim">What was measured before ' + esc(match.set || "this set") + ", on the models of their day. The page compares " +
      esc(match.set || "this set") + " on " + esc(match.model || "one model") + " only" +
      (left ? "; a model marked as left is not a provider of Yeah any more" : "") + ".</p>" +
      tableOf(["Run", "Set", "Model", "Each harness", "The numbers come from"],
        rest.map(function (run) {
          return [labelOfRun(run), run.set || "not named",
            (run.model || "not named") + (run.left ? " — left " + run.left : ""),
            run.sides.map(function (side) { return side.harness + " " + side.passed + " of " + side.tasks; }).join(", ") || "—",
            run.source === "history" ? "the live evidence; the records were not kept" : "the records of the runner"];
        })) + "</details>";
  }

  /* ---- the radar: many criteria on one dial ---- */

  function svgRadar(axes, title, note) {
    /* the dial is wide: its names and numbers stand outside the rim, on both sides */
    var size = 560, cx = size / 2, cy = size / 2 + 4, radius = 140;
    var n = axes.length;
    var harnesses = [];
    axes.forEach(function (axis) { axis.sides.forEach(function (side) { if (harnesses.indexOf(side.harness) < 0) { harnesses.push(side.harness); } }); });
    var angle = function (index) { return -Math.PI / 2 + 2 * Math.PI * index / n; };
    var point = function (index, scale) {
      var a = angle(index);
      return [cx + Math.cos(a) * radius * scale, cy + Math.sin(a) * radius * scale];
    };
    var parts = [];
    var rows = axes.map(function (axis) {
      return [axis.short + " (" + axis.label + ")"].concat(axis.sides.map(function (side) { return side.harness + ": " + side.shown; }));
    });

    parts.push(svgOpen(size, size, title + ". " + axes.map(function (axis) {
      return axis.label + ": " + axis.sides.map(function (side) { return side.harness + " " + side.shown; }).join(", ");
    }).join("; ")));

    [0.25, 0.5, 0.75, 1].forEach(function (scale) {
      var polygon = axes.map(function (axis, index) { return point(index, scale).map(function (v) { return num(v, 1); }).join(","); }).join(" ");
      parts.push('<polygon class="bench-svg__ring" points="' + polygon + '"/>');
    });
    axes.forEach(function (axis, index) {
      var end = point(index, 1);
      parts.push(svgLine(cx, cy, end[0], end[1], "bench-svg__spoke"));
      var label = point(index, 1.16);
      var anchor = Math.abs(label[0] - cx) < 16 ? "middle" : (label[0] > cx ? "start" : "end");
      parts.push(svgText(label[0], label[1], axis.short, "bench-svg__label", anchor));
      /* the numbers of both sides stand under the name of the measure */
      parts.push(svgText(label[0], label[1] + 15, axis.sides.map(function (side) { return side.brief; }).join(" · "), "bench-svg__scale", anchor));
    });

    harnesses.forEach(function (harness) {
      var vertices = axes.map(function (axis, index) {
        var side = axis.sides.filter(function (candidate) { return candidate.harness === harness; })[0];
        return side && side.scale !== null ? { index: index, side: side, point: point(index, side.scale) } : null;
      }).filter(function (vertex) { return vertex !== null; });
      if (!vertices.length) { return; }
      var polygon = vertices.map(function (vertex) { return vertex.point.map(function (v) { return num(v, 1); }).join(","); }).join(" ");
      var partial = vertices.length < n;
      if (vertices.length >= 2) {
        parts.push('<polygon class="bench-svg__area ' + harnessClass(harness) + (partial ? " is-partial" : "") + '" points="' + polygon + '"/>');
      }
      vertices.forEach(function (vertex) {
        parts.push('<circle class="bench-svg__mark ' + harnessClass(harness) + '" cx="' + num(vertex.point[0], 1) + '" cy="' + num(vertex.point[1], 1) +
          '" r="5"><title>' + attr(harness + " — " + axes[vertex.index].label + ": " + vertex.side.shown) + "</title></circle>");
      });
    });
    parts.push("</svg>");

    var missing = [];
    axes.forEach(function (axis) {
      axis.sides.forEach(function (side) { if (side.scale === null) { missing.push(side.harness + " has no journal for " + axis.short); } });
    });
    return figure("radar", '<div class="bench-svg-wrap">' + parts.join("") + "</div>", title,
      tableOf(["Measure"].concat(harnesses), rows),
      (harnesses.length < 2
        ? "Only one harness has run on this set: the dial puts it at the rim of every measure and compares nothing."
        : "The rim is the better side of each measure; the other side stands where its number is, and the numbers of both stand under each name. ") +
      (note || "") + (missing.length ? " " + esc(missing.join("; ")) + "." : ""));
  }

  /* ---- the race: the tasks passed against the seconds ---- */

  function niceTicks(span, count) {
    if (!known(span) || span <= 0) { return [0]; }
    var raw = span / count;
    var magnitude = Math.pow(10, Math.floor(Math.log(raw) / Math.LN10));
    var step = [1, 2, 5, 10].map(function (factor) { return factor * magnitude; }).filter(function (value) { return value >= raw; })[0] || magnitude;
    var ticks = [];
    for (var value = 0; value <= span + step * 0.001; value += step) { ticks.push(num(value, 3)); }
    return ticks;
  }

  function svgRace(race, when) {
    var width = 1100, height = 340, left = 64, right = 24, top = 28, bottom = 58;
    var plotWidth = width - left - right, plotHeight = height - top - bottom;
    var tasks = Math.max.apply(null, race.lanes.map(function (lane) { return lane.tasks.length; }).concat([1]));
    var span = Math.max(race.span, 1) * 1.03;
    var xOf = function (seconds) { return left + plotWidth * seconds / span; };
    var yOf = function (passed) { return top + plotHeight * (1 - passed / tasks); };
    var parts = [];
    var rows = [];
    var summary = race.lanes.map(function (lane) {
      return lane.harness + " passed " + lane.passed + " of " + lane.tasks.length + " in " + fmtSec(lane.elapsed);
    }).join("; ");

    parts.push(svgOpen(width, height, "The tasks passed against the seconds since each harness started. " +
      (when ? "The run of " + when + " is the one open on the page. " : "") + summary +
      ". Every lane counts from its own start."));

    niceTicks(span, 8).forEach(function (seconds) {
      var x = xOf(seconds);
      parts.push(svgLine(x, top, x, top + plotHeight, "bench-svg__grid"));
      parts.push(svgText(x, top + plotHeight + 20, fmtSec(seconds), "bench-svg__scale", "middle"));
    });
    for (var passed = 0; passed <= tasks; passed += Math.max(1, Math.ceil(tasks / 6))) {
      var y = yOf(passed);
      parts.push(svgLine(left, y, width - right, y, "bench-svg__grid"));
      parts.push(svgText(left - 10, y + 4, String(passed), "bench-svg__scale", "end"));
    }
    parts.push(svgText(width - right, top + plotHeight + 40, "seconds since each harness started", "bench-svg__axis", "end"));
    parts.push(svgText(18, top + plotHeight / 2, "tasks passed", "bench-svg__axis", "middle", "rotate(-90 18 " + num(top + plotHeight / 2, 1) + ")"));

    race.lanes.forEach(function (lane) {
      var points = cumulative(lane);
      var path = [];
      points.forEach(function (point, index) {
        var x = xOf(point.t), y = yOf(point.passed);
        if (index === 0) { path.push("M" + num(x, 1) + " " + num(y, 1)); }
        else {
          var previous = points[index - 1];
          path.push("L" + num(x, 1) + " " + num(yOf(previous.passed), 1));
          path.push("L" + num(x, 1) + " " + num(y, 1));
        }
        if (index > 0 && point.task) {
          var record = lane.tasks.filter(function (task) { return task.task === point.task; })[0];
          rows.push([record.title, lane.harness, statusOf(record.status).name, fmtSec(record.t0), fmtSec(record.wall), fmtSec(record.t1)]);
          if (record.status === "passed") {
            parts.push('<circle class="bench-svg__mark ' + harnessClass(lane.harness) + '" cx="' + num(x, 1) + '" cy="' + num(y, 1) + '" r="4"><title>' +
              attr(lane.harness) + " — " + attr(record.title) + " passed at " + fmtSec(record.t1) + "</title></circle>");
          }
        }
      });
      var end = xOf(lane.elapsed);
      path.push("L" + num(end, 1) + " " + num(yOf(lane.passed), 1));
      parts.push('<path class="bench-svg__line ' + harnessClass(lane.harness) + '" d="' + path.join(" ") + '"/>');
    });
    if (!race.timed) {
      parts.push(svgText(left + plotWidth / 2, top + 18, "placed by the sum of the wall clocks, in the order of the records: this run kept no instant",
        "bench-svg__head bench-svg__head--warn", "middle"));
    }
    parts.push("</svg>");

    return figure("race", '<div class="bench-svg-wrap">' + parts.join("") + "</div>",
      "The tasks passed against the seconds since each harness started: every lane counts from its own zero, so the two are read side by side whether they ran in one run or in two. A step is a task whose check passed; a task that failed leaves the line where it is.",
      tableOf(["Task", "Harness", "Status", "Started at", "Wall clock", "Ended at"], rows),
      race.timed ? "Every task carries the instant it started." : "This run kept no instant per task: the placement is an approximation.");
  }

  /* The same run, task by task: a bar per harness on the line of time. */
  /* the instant a run id names, as a reader reads it: 2026-12-25 15:11 */
  function labelOfRunId(id) {
    var match = /^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})Z$/.exec(String(id || ""));
    return match ? match[1] + "-" + match[2] + "-" + match[3] + " " + match[4] + ":" + match[5] : String(id || "");
  }

  function htmlRace(race, run) {
    var rows = [];
    var seen = {};
    race.lanes.forEach(function (lane) {
      lane.tasks.forEach(function (task) { if (!seen[task.task]) { seen[task.task] = true; rows.push(task); } });
    });
    var span = Math.max(race.span, 1);
    var room = span * 1.04;
    var ticks = niceTicks(room, 10).filter(function (seconds) { return seconds <= room; });
    var scale = ticks.map(function (seconds, at) {
      return '<span class="bench-race__tick' + (at === ticks.length - 1 ? " bench-race__tick--last" : "") + '" style="left:' +
        num(seconds / room * 100, 2) + '%"><span>' + esc(fmtSec(seconds)) + "</span></span>";
    }).join("");
    var body = rows.map(function (task) {
      var bars = race.lanes.map(function (lane, index) {
        var mine = lane.tasks.filter(function (candidate) { return candidate.task === task.task; })[0];
        if (!mine) { return ""; }
        var key = String(mine.status).replace(/[^a-z-]/g, "");
        var lost = mine.status === "failed" || mine.status === "blocked";
        var classes = "bench-race__bar " + harnessClass(lane.harness) + (lost ? " bench-status-bg--" + attr(key) : "");
        var style = "top:" + (index * 14) + "px;left:" + num(mine.t0 / room * 100, 2) +
          "%;width:" + num(Math.max(0.6, mine.wall / room * 100), 2) + "%";
        return '<button type="button" class="' + classes + '" style="' + style + '" ' +
          'data-journal="' + attr([lane.run || run.run, mine.task, lane.harness].join("|")) + '" title="' +
          attr(lane.harness + " — " + statusOf(mine.status).name + " in " + fmtSec(mine.wall) + ", started at " + fmtSec(mine.t0) +
            (lane.run && run.run && lane.run !== run.run ? ", from its run of " + labelOfRunId(lane.run) : "")) + '">' +
          '<span class="bench-race__seconds">' + esc(fmtSec(mine.wall)) + "</span></button>";
      }).join("");
      /* the glyphs of the row: one per harness, in the order of the lanes */
      var glyphs = race.lanes.map(function (lane) {
        var mine = lane.tasks.filter(function (candidate) { return candidate.task === task.task; })[0];
        return mine ? statusGlyph(mine.status) : "";
      }).join('<span class="bench-dim">/</span>');
      return '<div class="bench-race__row"><span class="bench-race__name">' + glyphs + " " + esc(task.title) +
        '</span><span class="bench-race__track">' + bars + "</span></div>";
    }).join("");
    var lanes = race.lanes.map(function (lane, index) {
      return '<span class="bench-race__lane" style="top:' + (index * 14) + 'px">' + harnessTag(lane.harness) + " " +
        lane.passed + " of " + lane.tasks.length + " · " + esc(fmtSec(lane.elapsed)) +
        (lane.run && run.run && lane.run !== run.run ? ' <span class="bench-dim">from its run of ' + esc(labelOfRunId(lane.run)) + "</span>" : "") + "</span>";
    }).join("");
    return '<div class="bench-race"><div class="bench-race__head"><span class="bench-race__lanes">' + lanes + "</span>" +
      '<span class="bench-race__scale">' + scale + "</span></div>" + body +
      (race.timed ? "" : '<p class="bench-note">This run kept no instant per task: the bars are placed by the sum of the wall clocks, in the order of the records.</p>') +
      "</div>";
  }

  /* ---- the cost: the wall clock against the calls of tools ---- */

  /* ---- the cost: every task a dot, one lane for each harness ---- */

  var COST_PANELS = [
    { id: "tokens", label: "tokens a task spent", unit: "tokens", log: false, fmt: fmtK,
      value: function (record) { return (known(record.input_tokens) ? record.input_tokens : 0) + (known(record.output_tokens) ? record.output_tokens : 0); } },
    { id: "tools", label: "calls of tools a task made", unit: "calls", log: false, fmt: fmtInt,
      value: function (record) { return record.tool_calls; } },
    { id: "requests", label: "requests to the model a task made", unit: "requests", log: false, fmt: fmtInt,
      value: function (record) { return record.model_requests; } },
    { id: "seconds", label: "seconds a task took, on a log scale", unit: "s", log: true, fmt: fmtSec,
      value: function (record) { return record.wall_clock_seconds; } }
  ];

  /* the ticks of a log scale inside the span: the densest of four
   * ladders of a decade that leaves at most four marks, so that the
   * labels of a narrow panel do not run into one another */
  function logTicks(min, max) {
    var ladders = [[1, 1.5, 2, 3, 5, 7], [1, 2, 5], [1, 3], [1]];
    for (var at = 0; at < ladders.length; at += 1) {
      var ticks = [];
      for (var decade = Math.pow(10, Math.floor(Math.log(min) / Math.LN10)); decade <= max * 10; decade *= 10) {
        ladders[at].forEach(function (factor) {
          var value = factor * decade;
          if (value >= min * 0.999 && value <= max * 1.001 && ticks.indexOf(value) < 0) { ticks.push(value); }
        });
      }
      ticks.sort(function (a, b) { return a - b; });
      if (ticks.length <= 4) { return ticks; }
    }
    return [min, max];
  }

  /* The cost of a task, harness under harness: a panel per measure, a
   * lane per harness, a dot per task that ran, and the median of the
   * lane drawn through its dots.  Both lanes of a panel share one
   * scale, so that a dot is read against the lane below it. */
  function svgCostStrips(records, match, note) {
    var width = 1000, panelWidth = 250, height = 312, inset = 16, top = 54, laneHeight = 98, gap = 12;
    var harnesses = [match.yeah ? match.yeah.side.harness : "yeah"].concat(match.other ? [match.other.side.harness] : []);
    var parts = [];
    var summary = [];
    COST_PANELS.forEach(function (panel, at) {
      var x0 = at * panelWidth;
      var plot = panelWidth - 2 * inset;
      var rows = records.filter(function (record) { return ran(record.status) && known(panel.value(record)) && panel.value(record) > 0; });
      var values = rows.map(function (record) { return panel.value(record); });
      var min = Math.min.apply(null, values.concat([1])), max = Math.max.apply(null, values.concat([1]));
      /* a linear scale starts at zero; a log scale starts a little under the smallest task */
      var lo = panel.log ? Math.log(min / 1.15) : 0;
      var hi = panel.log ? Math.log(max * 1.12) : max * 1.1;
      var place = function (value) { return panel.log ? Math.log(value) : value; };
      var xOf = function (value) { return x0 + inset + plot * (place(value) - lo) / (hi - lo); };
      parts.push(svgText(x0 + inset, 22, panel.label, "bench-svg__label", "start"));
      var line = [];
      harnesses.forEach(function (harness, lane) {
        var mine = rows.filter(function (record) { return record.harness === harness; })
          .sort(function (a, b) { return panel.value(a) - panel.value(b); });
        var y = top + lane * (laneHeight + gap);
        var middle = y + laneHeight / 2 + 8;
        var med = mine.length ? median(mine.map(function (record) { return panel.value(record); })) : null;
        parts.push(svgText(x0 + inset, y - 4, harness, "bench-svg__head " + harnessClass(harness), "start"));
        parts.push(svgText(x0 + panelWidth - inset, y - 4, med !== null ? "median " + panel.fmt(med) : "no task ran", "bench-svg__scale", "end"));
        parts.push(svgLine(x0 + inset, middle, x0 + panelWidth - inset, middle, "bench-svg__lane-rule"));
        if (med !== null) { parts.push(svgLine(xOf(med), y + 8, xOf(med), y + laneHeight, "bench-svg__median " + harnessClass(harness))); }
        /* dots that fall on one place climb and descend from the rule */
        var buckets = {};
        mine.forEach(function (record) {
          var value = panel.value(record);
          var x = xOf(value);
          var bucket = Math.round(x / 10);
          buckets[bucket] = (buckets[bucket] || 0) + 1;
          var dy = [0, -12, 12, -24, 24, -36, 36][(buckets[bucket] - 1) % 7];
          /* a dot wears the colour of its harness; a task that was lost wears its colour over it */
          var lost = record.status === "failed" || record.status === "blocked";
          var key = String(record.status).replace(/[^a-z-]/g, "");
          parts.push('<circle class="bench-svg__dot ' + harnessClass(harness) + (lost ? " bench-status-bg--" + attr(key) : "") + '" cx="' + num(x, 1) +
            '" cy="' + num(middle + dy, 1) + '" r="5"><title>' + attr(record.title + " — " + harness + ": " + panel.fmt(value) + " " + panel.unit +
            ", " + statusOf(record.status).name) + "</title></circle>");
        });
        line.push(harness + " median " + panel.fmt(med) + " " + panel.unit + " over " + mine.length + " tasks");
      });
      summary.push(panel.label + ": " + line.join(", "));
      var ticks = panel.log ? logTicks(min, max) : niceTicks(max * 1.1, 4);
      var bottom = top + harnesses.length * (laneHeight + gap) + 6;
      ticks.forEach(function (value) { parts.push(svgText(xOf(value), bottom, panel.fmt(value), "bench-svg__scale", "middle")); });
    });
    parts.unshift(svgOpen(width, height, "The cost of a task, harness under harness: a dot per task, the median of each lane. " + summary.join("; ") + "."));
    parts.push("</svg>");
    var table = records.filter(function (record) { return ran(record.status); }).map(function (record) {
      return [record.title, record.harness, COST_PANELS[0].fmt(COST_PANELS[0].value(record)), fmtInt(record.tool_calls), fmtInt(record.model_requests),
        fmtSec(record.wall_clock_seconds), statusOf(record.status).name];
    });
    return figure("cost", '<div class="bench-svg-wrap">' + parts.join("") + "</div>",
      "Every task that ran is a dot in the lane of its harness, in the colour of the harness; a task that was lost wears its colour over it. " +
      "The line is the median of its lane, and both lanes of a panel share one scale. " +
      "The seconds are on a log scale, so that one slow task does not fold the rest into a corner." + (note ? " " + esc(note) : ""),
      tableOf(["Task", "Harness", "Tokens", "Calls of tools", "Requests", "Wall clock", "Status"], table));
  }

  /* The price of a passed task, per harness: bars of HTML, not of SVG. */
  function htmlCost(run) {
    var sides = run.sides.filter(function (side) { return side.passed > 0; });
    var metrics = [
      { label: "tokens per passed task", unit: "tokens",
        value: function (side) { return measured(side) && (known(side.inputTokens) || known(side.outputTokens)) ? ((side.inputTokens || 0) + (side.outputTokens || 0)) / side.passed : null; },
        show: fmtK },
      { label: "calls of tools per passed task", unit: "calls",
        value: function (side) { return measured(side) && known(side.toolCalls) ? side.toolCalls / side.passed : null; }, show: function (value) { return num(value, 1); } },
      { label: "requests to the model per passed task", unit: "requests",
        value: function (side) { return measured(side) && known(side.modelRequests) ? side.modelRequests / side.passed : null; }, show: function (value) { return num(value, 1); } },
      { label: "median wall clock per passed task", unit: "seconds",
        value: function (side) { return side.wallMedianPassed; }, show: fmtSec }
    ];
    var html = metrics.map(function (metric) {
      var values = sides.map(function (side) { return metric.value(side); });
      var best = Math.min.apply(null, values.filter(known).concat([Infinity]));
      var worst = Math.max.apply(null, values.filter(known).concat([0]));
      var bars = sides.map(function (side, index) {
        var value = values[index];
        var width = known(value) && worst ? Math.max(2, value / worst * 100) : 0;
        var ratio = known(value) && known(best) && best > 0 ? value / best : null;
        return '<div class="bench-bar"><span class="bench-bar__name">' + harnessTag(side.harness) + '</span>' +
          '<span class="bench-bar__track"><span class="bench-bar__fill ' + harnessClass(side.harness) + '" style="width:' + num(width, 1) + '%"></span></span>' +
          '<span class="bench-bar__value">' + (known(value) ? esc(metric.show(value) + " " + metric.unit) : '<span class="bench-dim">no journal</span>') +
          (ratio !== null && ratio > 1.05 ? ' <span class="bench-dim">×' + num(ratio, 1) + " of the better side</span>" : "") + "</span></div>";
      }).join("");
      return '<div class="bench-cost"><h4 class="bench-cost__title">' + esc(metric.label) + "</h4>" + bars + "</div>";
    }).join("");
    return '<div class="bench-costs">' + html + "</div>";
  }

  /* ------------------------------------------------------------ *
   * The runs, one card each: what ran, on which version, and what came
   * of it.  The page types no number: a card is the entry of the index.
   * ------------------------------------------------------------ */

  function htmlRunCard(run, selected) {
    var sides = run.sides.map(function (side) {
      return '<span class="bench-card__side">' + harnessTag(side.harness) + "<strong>" + side.passed + "</strong> of " + side.tasks +
        (side.failed ? ', <span class="bench-dim">' + side.failed + " failed</span>" : "") +
        (side.blocked ? ', <span class="bench-dim">' + side.blocked + " blocked</span>" : "") + "</span>";
    }).join("");
    var provenance = run.source === "history"
      ? '<span class="bench-dim">an aggregate of the live evidence; the records of this run were not kept</span>'
      : (run.header ? "" : '<span class="bench-dim">the version read back out of git at the instant of the run</span>');
    var losses = (run.losses || []).map(function (loss) {
      return esc(loss.harness + " lost " + loss.task + (loss.how ? ": " + loss.how : ""));
    }).join("; ");
    return '<article class="bench-card' + (selected ? " is-selected" : "") + '">' +
      '<div class="bench-card__head"><span class="bench-card__when">' + esc(labelOfRun(run)) + "</span>" +
      '<span class="bench-card__tags">' + esc(run.set || "set not named") + " · " + esc(run.model || "model not named") + "</span></div>" +
      (run.compare ? "" : '<div class="bench-dim">Yeah alone — no competitor ran in this one</div>') +
      '<div class="bench-card__sides">' + sides + "</div>" +
      '<div class="bench-card__meta">' + (run.yeahVersion ? "Yeah " + esc(fmtVersion(run.yeahVersion)) : "Yeah, version not kept") +
      (run.yeahDirty ? ' <span class="bench-dim">(a tree with uncommitted changes)</span>' : "") +
      (run.source === "runner" ? "" : "") + (provenance ? " · " + provenance : "") + "</div>" +
      (run.note ? '<p class="bench-card__note" title="' + attr(run.note) + '">' + esc(truncate(run.note, 220)) + "</p>" : "") +
      (losses ? '<p class="bench-card__note">The losses: ' + losses + "</p>" : "") +
      (run.recordsKept && run.run ? '<div class="bench-card__actions"><button type="button" class="bench-button" data-run="' + attr(run.run) +
        '">' + (run.compare ? "the race of this run" : "the run task by task") + "</button></div>" : "") +
      "</article>";
  }

  function htmlRunCards(runs, selectedRun) {
    var newestFirst = runs.slice().reverse();
    var newest = newestFirst.slice(0, 3).map(function (run) { return htmlRunCard(run, run.run === selectedRun); }).join("");
    var older = newestFirst.slice(3).map(function (run) { return htmlRunCard(run, run.run === selectedRun); }).join("");
    return '<div class="bench-cards">' + newest + "</div>" +
      (older ? '<details class="bench-more"><summary>' + (newestFirst.length - 3) + " earlier runs</summary>" +
        '<div class="bench-cards">' + older + "</div></details>" : "");
  }

  /* The strip above everything: the latest comparison, in four numbers
   * and one sentence.  A verdict is drawn only where the owner declared
   * a floor for the set; the floors of v3 were not renewed for v4
   * (docs/PLAN.md §17.2), and the strip says so instead of inventing one. */
  var RENEWED = { "parity-set-v3": { floor: "at least 20 of 24 tasks, and at most one task behind the comparator" } };

  function verdictOf(subject) {
    /* the subject is a match-up (the latest run of each harness) or a
     * single run, as the tests and the older callers pass one */
    var match = subject && subject.yeah && subject.yeah.side ? subject : null;
    var run = match ? match.yeah.run : subject;
    var yeah = match ? match.yeah.side : yeahOf(run);
    var other = match && match.other ? match.other.side : (match ? null : competitorsOf(run)[0]);
    var otherRun = match && match.other ? match.other.run : (other ? run : null);
    var verdict = { run: run, yeah: yeah, other: other, otherRun: otherRun, sameRun: !!(other && otherRun && otherRun === run),
      validity: null, parity: null, cost: null };
    if (!run || !yeah || !other) { return verdict; }
    var ranYeah = yeah.passed + yeah.failed, ranOther = other.passed + other.failed;
    var standing = Math.max(yeah.tasks, other.tasks);
    verdict.validity = (ranYeah >= Math.ceil(standing * 16 / 27) && ranOther >= Math.ceil(standing * 16 / 27))
      ? "Valid for parity: " + ranYeah + " tasks ran on the side of Yeah and " + ranOther + " on the other"
      : "Invalid for parity: only " + ranYeah + " tasks ran on the side of Yeah and " + ranOther + " on the other";
    var renewed = RENEWED[run.set];
    verdict.parity = renewed
      ? "the floor of " + run.set + " — " + renewed.floor
      : "no verdict: the floors were declared for parity-set-v3 and were not renewed for " + String(run.set || "this set") + "; parity is not claimed";
    if (known(yeah.wallMedianPassed) && known(other.wallMedianPassed) && other.wallMedianPassed > 0) {
      var ratio = yeah.wallMedianPassed / other.wallMedianPassed;
      verdict.costRatio = ratio;
      verdict.cost = ratio > 2 ? "cost-flag: ×" + num(ratio, 2) + " the wall clock of the comparator per passed task" :
        "×" + num(ratio, 2) + " the wall clock of the comparator per passed task, under the bar of 2 of the cost-flag";
    }
    return verdict;
  }

  function htmlStrip(verdict) {
    var run = verdict.run;
    if (!run) { return '<p class="prose">No run is published yet.</p>'; }
    var yeah = verdict.yeah, other = verdict.other;
    var metrics = '<div class="bench-metrics">' +
      '<div class="bench-metric"><span class="bench-metric__label">' + harnessTag(yeah ? yeah.harness : "yeah") + " passed</span>" +
        '<span class="bench-metric__value">' + (yeah ? yeah.passed + '<small> of ' + yeah.tasks + "</small>" : "—") +
        (yeah ? '<span class="bench-metric__note">' + esc(labelOfRun(run)) + "</span>" : "") + "</span></div>" +
      (other ? '<div class="bench-metric"><span class="bench-metric__label">' + harnessTag(other.harness) + " passed</span>" +
        '<span class="bench-metric__value">' + other.passed + '<small> of ' + other.tasks + "</small>" +
        '<span class="bench-metric__note">' + esc(verdict.sameRun ? "the same run" : labelOfRun(verdict.otherRun)) + "</span></span></div>" : "") +
      '<div class="bench-metric"><span class="bench-metric__label">model</span><span class="bench-metric__value bench-metric__value--text">' + esc(run.model || "not named") + "</span></div>" +
      '<div class="bench-metric"><span class="bench-metric__label">Yeah</span><span class="bench-metric__value bench-metric__value--text">' +
        esc(run.yeahVersion ? fmtVersion(run.yeahVersion) : "version not kept") + "</span></div></div>";
    var lines = [];
    if (verdict.validity) { lines.push(verdict.validity + "."); }
    if (verdict.sameRun) {
      lines.push("Both harnesses ran in the same run, " + labelOfRun(run) + ".");
    } else if (other) {
      lines.push("Measured in different runs: Yeah on " + labelOfRun(run) + " on " + fmtVersion(run.yeahVersion) +
        ", " + other.harness + " on " + labelOfRun(verdict.otherRun) + " — its latest run on this set.");
    }
    if (verdict.parity) { lines.push(verdict.parity.charAt(0).toUpperCase() + verdict.parity.slice(1) + "."); }
    if (verdict.cost) { lines.push("The cost: " + verdict.cost + "."); }
    if (!other) { lines.push("No competitor has run on " + (run.set || "this set") + " yet: the page compares nothing here."); }
    lines.push("The set is " + (run.set || "not named") + ".");
    return '<div class="bench-strip">' + metrics +
      '<p class="bench-strip__verdict">' + lines.map(function (line) { return esc(line); }).join(" ") + "</p></div>";
  }

  /* ---- the matrix: every task against the runs that keep records ---- */

  function htmlMatrix(runs, tasks, recordsOf) {
    /* a column is a full run of its set: a spot run of one task would be a column of empty cells */
    var fullest = {};
    runs.forEach(function (run) {
      if (run.source === "runner" && run.run) { fullest[run.set || ""] = Math.max(fullest[run.set || ""] || 0, taskCount(run)); }
    });
    var columns = runs.filter(function (run) {
      return run.source === "runner" && run.run && taskCount(run) >= fullest[run.set || ""];
    }).slice(-6);
    var harnesses = harnessOrder(columns);
    var head = '<tr><th scope="col">The task</th>' + columns.map(function (run) {
      return '<th scope="col"><span class="bench-mx__date">' + esc(fmtDate(run.when)) + "</span>" +
        '<span class="bench-mx__version">' + esc(run.yeahVersion ? fmtVersion(run.yeahVersion) : "—") + "</span></th>";
    }).join("") + "</tr>";
    var body = (tasks.categories || []).map(function (category) {
      var group = (tasks.tasks || []).filter(function (task) { return task.category === category; });
      if (!group.length) { return ""; }
      var title = '<tr class="bench-mx__group"><th scope="rowgroup" colspan="' + (columns.length + 1) + '">' +
        esc(categoryLabel(category)) + '<span class="bench-dim"> ' + group.length + (group.length === 1 ? " task" : " tasks") + "</span></th></tr>";
      var rows = group.map(function (task) {
        var cells = columns.map(function (run) {
          var records = (recordsOf[run.run] || []).filter(function (record) { return record.task === task.id; });
          if (!records.length) { return '<td class="bench-mx__cell is-empty">·</td>'; }
          return '<td class="bench-mx__cell">' + records.map(function (record) {
            /* a run whose journals are still on the site opens them; one
             * whose journals were pruned, or that kept none, shows its marks */
            var openable = run.journals === "present" && !!(record.journal || record.transcript);
            var label = record.harness + " — " + statusOf(record.status).name + " in " + fmtSec(record.wall_clock_seconds) +
              (record.reason ? "; " + record.reason : "");
            var inner = statusGlyph(record.status);
            return openable
              ? '<button type="button" class="bench-mx__mark ' + harnessClass(record.harness) + '" data-journal="' +
                attr([run.run, task.id, record.harness].join("|")) + '" title="' + attr(label) + '" aria-label="' + attr(label) + '">' + inner + "</button>"
              : '<span class="bench-mx__mark ' + harnessClass(record.harness) + '" title="' + attr(label) + '">' + inner + "</span>";
          }).join("") + "</td>";
        }).join("");
        return '<tr><th scope="row">' + esc(task.title) + "</th>" + cells + "</tr>";
      }).join("");
      return title + rows;
    }).join("");
    var marks = harnesses.map(function (harness) {
      return '<span class="bench-mx__key">' + harnessTag(harness) + " " + statusGlyph("passed") + " " + statusGlyph("failed") + "</span>";
    }).join("");
    return '<div class="bench-matrix"><p class="bench-dim">A mark by a task is that run on that task: ' + harnesses.join(" against ") +
      ". A mark opens the journal of the task.</p>" +
      '<div class="ref-table-wrap"><table class="ref-table bench-table bench-mx"><thead>' + head + "</thead><tbody>" + body + "</tbody></table></div>" +
      (columns.length ? "" : '<p class="prose">No run with its records is published yet.</p>') + "</div>";
  }

  /* ------------------------------------------------------------ *
   * The journals.  Two shapes are read: the journal of Yeah (a record
   * per event of the kernel) and the journal a harness prints as JSON
   * lines (pi does).  Both become the same thing -- a list of steps, a
   * step being one request to the model with the tools it led to -- so
   * that the reader reads a run, and not the format of its writer.
   * ------------------------------------------------------------ */

  function parseJournal(text) {
    return String(text || "").split("\n").reduce(function (events, line) {
      if (!line.trim()) { return events; }
      try {
        var event = JSON.parse(line);
        if (event && typeof event === "object") { events.push(event); }
      } catch (error) {
        events.push({ type: "unparsable", raw: line });
      }
      return events;
    }, []);
  }

  function newStep(number, t0) {
    return { kind: "step", n: number, t0: t0, t1: null, tokensIn: null, tokensOut: null, cached: null,
      reasoning: [], text: [], tools: [], finish: null, modelMs: null, toolsMs: null, toolsApprox: false };
  }

  function newTool(id, name, args) {
    return { id: id, name: name || "tool", kind: kindOfTool(name), args: args === undefined ? null : args,
      permission: null, result: null, ok: null, durationMs: null, exit: null, truncated: false, t0: null, t1: null };
  }

  function resultText(tool) {
    if (tool.result === null || tool.result === undefined) { return ""; }
    if (typeof tool.result === "string") { return tool.result; }
    if (tool.result && Array.isArray(tool.result.content)) {
      return tool.result.content.map(function (block) {
        return block && typeof block.text === "string" ? block.text : JSON.stringify(block, null, 1);
      }).join("\n");
    }
    return JSON.stringify(tool.result, null, 1);
  }

  function lastStep(steps) {
    for (var index = steps.length - 1; index >= 0; index -= 1) {
      if (steps[index].kind === "step") { return steps[index]; }
    }
    return null;
  }

  function newNotice(type, t0, text) {
    return { kind: "notice", notice: type, t0: t0, text: text === undefined ? null : String(text) };
  }

  function stepsYeah(events) {
    var steps = [];
    var pending = {};
    var lastTool = null;
    var lastTs = null;
    var inputPrompt = null;
    events.forEach(function (event) {
      var type = event.type;
      var ts = whenMs(event.timestamp);
      if (ts !== null) { lastTs = ts; }
      var current = lastStep(steps);
      if (type === "request-started") {
        steps.push(newStep(steps.filter(function (entry) { return entry.kind === "step"; }).length + 1, ts));
        return;
      }
      if (type === "user-message") { inputPrompt = event.payload; return; }
      if (!current) {
        if (type === "tool-request" || type === "reasoning" || type === "assistant-message") {
          /* a journal that starts after its first request was started:
           * the step is made where the first event of it arrives */
          current = newStep(1, ts);
          steps.push(current);
        } else if (type === "nudge" || type === "stray-text" || type === "error" || type === "unfinished") {
          steps.push(newNotice(type, ts, event.payload));
        } else {
          return;
        }
      }
      if (type === "usage" && current.kind === "step") {
        current.tokensIn = event.input; current.tokensOut = event.output; current.cached = event.cached;
      } else if (type === "reasoning" && typeof event.payload === "string") {
        current.reasoning.push(event.payload);
      } else if (type === "assistant-message" && typeof event.payload === "string") {
        current.text.push(event.payload);
      } else if (type === "finish") {
        current.finish = event.summary || "";
      } else if (type === "tool-request") {
        var tool = newTool(event.tool_call_id, event.tool, event.named_args && Object.keys(event.named_args).length ? event.named_args : event.args);
        tool.t0 = ts;
        current.tools.push(tool);
        pending[event.tool_call_id] = tool;
        lastTool = tool;
      } else if (type === "permission-decision") {
        var asked = pending[event.tool_call_id] || lastTool;
        if (asked) { asked.permission = { effect: event.effect, reply: event.reply }; }
      } else if (type === "tool-end") {
        var ended = pending[event.tool_call_id] || lastTool;
        if (ended) {
          ended.result = event.payload;
          ended.ok = event.ok === undefined ? null : !!event.ok;
          ended.durationMs = known(event.duration_ms) ? event.duration_ms : null;
          ended.exit = known(event.exit_code) ? event.exit_code : null;
          ended.truncated = !!(event.details && event.details.truncated);
          ended.t1 = ts;
        }
      } else if (type === "nudge" || type === "stray-text" || type === "error" || type === "unfinished") {
        steps.push(newNotice(type, ts, event.payload));
      }
    });
    var stepList = steps.filter(function (entry) { return entry.kind === "step"; });
    stepList.forEach(function (step, index) {
      var next = stepList[index + 1];
      step.t1 = next ? next.t0 : (lastTs !== null ? lastTs : step.t0);
      if (step.t1 === null || step.t1 < step.t0) { step.t1 = step.t0; }
      var toolsMs = sum(step.tools.map(function (tool) {
        if (known(tool.durationMs)) { return tool.durationMs; }
        return tool.t0 !== null && tool.t1 !== null ? tool.t1 - tool.t0 : 0;
      }));
      step.toolsMs = toolsMs;
      step.modelMs = Math.max(0, step.t1 - step.t0 - toolsMs);
    });
    return { shape: "yeah", steps: steps.sort(function (a, b) { return (a.t0 || 0) - (b.t0 || 0); }), prompt: inputPrompt };
  }

  function stepsPi(events) {
    var steps = [];
    var pending = {};
    var prompt = null;
    events.forEach(function (event) {
      var message = event.message || {};
      if (event.type === "message_end" && message.role === "user") {
        var blocks = Array.isArray(message.content) ? message.content : [];
        var text = blocks.filter(function (block) { return block && typeof block.text === "string"; }).map(function (block) { return block.text; });
        if (text.length && !prompt) { prompt = text.join("\n"); }
        return;
      }
      if (event.type === "message_start" && message.role === "assistant") {
        var step = newStep(steps.filter(function (entry) { return entry.kind === "step"; }).length + 1, whenMs(message.timestamp));
        steps.push(step);
        return;
      }
      var current = lastStep(steps);
      if (event.type === "message_end" && message.role === "assistant" && current) {
        current.t1 = whenMs(message.timestamp);
        var usage = message.usage || {};
        current.tokensIn = usage.input; current.tokensOut = usage.output; current.cached = usage.cacheRead;
        (Array.isArray(message.content) ? message.content : []).forEach(function (block) {
          if (!block) { return; }
          if (block.type === "thinking" && typeof block.thinking === "string") { current.reasoning.push(block.thinking); }
          else if (block.type === "text" && typeof block.text === "string") { current.text.push(block.text); }
          else if (block.type === "toolCall") {
            var tool = newTool(block.id, block.name, block.arguments);
            current.tools.push(tool);
            pending[block.id] = tool;
          }
        });
        if (message.stopReason && message.stopReason !== "stop" && message.stopReason !== "end_turn" && message.stopReason !== "toolUse") {
          steps.push(newNotice("stop", current.t1, "the model stopped with " + message.stopReason));
        }
      } else if (event.type === "tool_execution_start") {
        var started = pending[event.toolCallId];
        if (!started) {
          started = newTool(event.toolCallId, event.toolName, event.args);
          if (current) { current.tools.push(started); }
          pending[event.toolCallId] = started;
        }
        if (event.args !== undefined) { started.args = event.args; }
      } else if (event.type === "tool_execution_end") {
        var ended = pending[event.toolCallId];
        if (!ended) {
          ended = newTool(event.toolCallId, event.toolName, null);
          if (current) { current.tools.push(ended); }
        }
        ended.result = event.result;
        ended.ok = event.isError === undefined ? null : !event.isError;
      }
    });
    /* pi times its messages and not its tools: the tools of a step ran
     * in the gap between the answer that called them and the next
     * request, and the gap is what the picture shows. */
    var stepList = steps.filter(function (entry) { return entry.kind === "step"; });
    stepList.forEach(function (step, index) {
      var next = stepList[index + 1];
      if (step.t0 === null) { step.t0 = step.t1; }
      if (step.t1 === null) { step.t1 = step.t0; }
      var whole = next ? next.t0 : step.t1;
      step.modelMs = Math.max(0, step.t1 - step.t0);
      step.toolsMs = Math.max(0, whole - step.t1);
      step.toolsApprox = step.tools.length > 0;
      if (step.tools.length) {
        var each = step.toolsMs / step.tools.length;
        step.tools.forEach(function (tool, toolIndex) {
          tool.durationMs = each;
          tool.t0 = step.t1 + each * toolIndex;
          tool.t1 = tool.t0 + each;
        });
      }
    });
    return { shape: "pi", steps: steps, prompt: prompt };
  }

  function journalOf(text) {
    var events = parseJournal(text);
    if (!events.length) { return { shape: "empty", steps: [], prompt: null, events: events, text: String(text || "") }; }
    var first = events[0].type === "runner_note" ? events[1] : events[0];
    var journal = first && first.type === "session" ? stepsPi(events) : stepsYeah(events);
    journal.events = events;
    journal.text = String(text || "");
    journal.kept = events.filter(function (event) { return event.type === "runner_note"; }).map(function (event) { return event.note; });
    return journal;
  }

  function stepList(journal) {
    return journal.steps.filter(function (entry) { return entry.kind === "step"; });
  }

  function toolHeadline(tool) {
    var args = tool.args;
    if (args === null || args === undefined) { return ""; }
    if (typeof args !== "object") { return String(args); }
    var keys = ["command", "path", "pattern", "query", "file", "summary", "content", "old_text", "new_text"];
    for (var index = 0; index < keys.length; index += 1) {
      var value = args[keys[index]];
      if (typeof value === "string" && value) { return value; }
    }
    var rest = Object.keys(args).filter(function (key) { return typeof args[key] === "string" && args[key]; });
    return rest.length ? args[rest[0]] : Object.keys(args).join(", ");
  }

  /* The language of a result, by the tool and by the name of its file. */
  function languageOf(tool) {
    var head = toolHeadline(tool);
    var extension = (head.match(/\.([a-zA-Z0-9]+)(?::\d+)?$/) || [])[1];
    var byExtension = { el: "elisp", elc: "elisp", sh: "bash", json: "json", diff: "diff", patch: "diff" };
    if (tool.name === "elisp-check" || tool.name === "introspect") { return "elisp"; }
    if (extension && byExtension[extension.toLowerCase()]) { return byExtension[extension.toLowerCase()]; }
    if (tool.name === "write" || tool.name === "edit") {
      var body = resultText(tool);
      return /^(@@|--- |\+\+\+ |Index: )/m.test(body) ? "diff" : (extension ? extension.toLowerCase() : "text");
    }
    return "text";
  }

  /* ------------------------------------------------------------ *
   * The colour of code: the faces of font-lock, as the frame wears
   * them.  A scanner per language, one expression in the order of its
   * alternatives, so that a comment is taken before a keyword in it.
   * ------------------------------------------------------------ */

  var ELISP_KEYWORDS = "defun|defmacro|defsubst|defadvice|cl-defun|cl-defmacro|defvar|defvar-local|defconst|defcustom|defface|defalias|lambda|let|let\\*|setq|setq-default|setq-local|cond|if|when|unless|progn|prog1|prog2|while|until|dolist|dotimes|condition-case|unwind-protect|save-excursion|save-current-buffer|save-restriction|save-match-data|pcase|pcase-let|cl-loop|cl-letf|require|provide|autoload|quote|function|interactive|catch|throw|with-current-buffer|with-temp-buffer|with-temp-file|with-output-to-string|and|or";
  var ELISP_BUILTINS = "car|cdr|cons|list|listp|consp|null|not|nth|nthcdr|car-safe|cdr-safe|append|reverse|nreverse|length|seq-length|mapcar|mapc|seq-map|seq-filter|seq-remove|seq-find|seq-some|seq-everyp|cl-remove-if|cl-remove-if-not|cl-find-if|cl-count-if|cl-some|cl-everyp|format|format-time-string|string|stringp|string=|string-equal|string-match|string-match-p|string-trim|string-join|split-string|replace-regexp-in-string|substring|aref|elt|concat|insert|insert-and-inherit|buffer-substring|buffer-substring-no-properties|delete-region|goto-char|point|point-min|point-max|line-beginning-position|line-end-position|forward-line|re-search-forward|re-search-backward|search-forward|looking-at|looking-at-p|equal|eq|eql|=|<|>|<=|>=|1\\+|1-|max|min|abs|floor|ceiling|round|number-to-string|string-to-number|integerp|numberp|floatp|boundp|fboundp|symbol-value|symbol-name|symbolp|keywordp|funcall|apply|funcall-interactively|run-hooks|add-hook|remove-hook|make-process|make-network-process|accept-process-output|process-live-p|process-status|process-exit-status|start-process|call-process|file-exists-p|file-directory-p|file-readable-p|expand-file-name|file-name-nondirectory|file-name-directory|file-name-as-directory|directory-files|make-directory|delete-directory|delete-file|copy-file|rename-file|write-region|json-parse-string|json-encode|json-parse-buffer|message|error|signal|user-error|warn|princ|prin1|print|terpri|with-temp-file|ignore-errors|ignore|identity|generate-new-buffer|get-buffer-create|kill-buffer|with-current-buffer|current-buffer|set-buffer|get-buffer|buffer-name|buffer-file-name|default-directory|load|load-file|featurep|provide|require";

  function highlight(code, language) {
    var text = String(code === undefined || code === null ? "" : code);
    /* a result beyond this size is shown as it is: the colour of a
     * flooded output is not worth the wait */
    if (text.length > 200000) { return esc(text); }
    var rules = {
      elisp: [
        [/;[^\n]*/g, "c"],
        [/"(?:[^"\\\n]|\\.)*"/g, "s"],
        [new RegExp("\\b(?:" + ELISP_KEYWORDS + ")\\b", "g"), "k"],
        [new RegExp("\\b(?:" + ELISP_BUILTINS + ")\\b", "g"), "b"],
        [/\b(?:nil|t)\b/g, "n"],
        [/\(?-?\d+(?:\.\d+)?\b/g, "n"],
        [/^\s*'\(?[a-zA-Z][\w-]*/gm, "t"]
      ],
      bash: [
        [/(?<=\s)#[^\n]*/g, "c"],
        [/'[^'\n]*'|"(?:[^"\\]|\\.)*"/g, "s"],
        [/(?<=^|[;&|]\s*)(?:[A-Za-z0-9_./-]*\/)?(?:sudo|emacs|bash|sh|cat|ls|grep|find|wc|sed|awk|head|tail|printf|echo|cd|mkdir|rm|cp|mv|chmod|test|ps|pgrep|pkill|kill|setsid|sleep)\b/gm, "k"],
        [/\$\{?[A-Za-z_][A-Za-z0-9_]*\}?|\$\?|\$\$/g, "b"],
        [/(?<=\s)--?[A-Za-z][A-Za-z0-9-]*/g, "t"],
        [/\b\d+(?:\.\d+)?\b/g, "n"]
      ],
      json: [
        [/"(?:[^"\\]|\\.)*"(?=\s*:)/g, "k"],
        [/"(?:[^"\\]|\\.)*"/g, "s"],
        [/\b(?:true|false|null)\b/g, "b"],
        [/-?\b\d+(?:\.\d+)?(?:[eE][+-]?\d+)?\b/g, "n"]
      ],
      diff: [
        [/^\+\+\+ .*$/gm, "t"],
        [/^--- .*$/gm, "c"],
        [/^@@.*@@.*$/gm, "k"],
        [/^\+(?!\+\+).*$/gm, "t"],
        [/^-(?!--).*$/gm, "e"],
        [/^(?:diff|index|old mode|new mode|new file|deleted file|similarity|rename) .*$|^\*.*$/gm, "c"]
      ]
    };
    var list = rules[language] || [];
    if (!list.length) { return esc(text); }
    /* one expression: the alternatives in the order of the language, so
     * that the first match at a position is the one the language means */
    var source = list.map(function (rule) { return "(" + rule[0].source + ")"; }).join("|");
    var flags = "g" +
      (list.some(function (rule) { return rule[0].ignoreCase; }) ? "i" : "") +
      (list.some(function (rule) { return rule[0].multiline; }) ? "m" : "");
    var scanner = new RegExp(source, flags);
    return text.replace(scanner, function (match) {
      for (var index = 0; index < list.length; index += 1) {
        if (arguments[index + 1] !== undefined) {
          return '<span class="tok-' + list[index][1] + '">' + esc(match) + "</span>";
        }
      }
      return esc(match);
    });
  }

  /* ------------------------------------------------------------ *
   * The journal of one task, as a reader reads it: a strip of time, a
   * rail of steps, and a card per step.  The machinery of the kernel
   * (the queue, the permissions asked, the requests started) folds
   * into the cards it belongs to; the reasoning folds shut; a long
   * result folds after its first lines and opens whole on a click.
   * ------------------------------------------------------------ */

  var NOTICE_TEXT = {
    nudge: "the harness nudged the model",
    "stray-text": "the model described a step instead of calling a tool",
    error: "an error",
    unfinished: "the run did not finish",
    stop: "the model stopped",
    unparsable: "a line the journal holds that is not JSON"
  };

  function truncate(text, limit) {
    var value = String(text === undefined || text === null ? "" : text);
    return value.length > limit ? value.slice(0, limit - 1) + "…" : value;
  }

  /* The strip of a task: the time of the model and the time of the
   * tools, in order, each as wide as it took. */
  function segmentsOf(journal) {
    var segments = [];
    stepList(journal).forEach(function (step) {
      if (step.modelMs > 0) {
        segments.push({ kind: "model", ms: step.modelMs, step: step.n, label: "the model" });
      }
      step.tools.forEach(function (tool) {
        segments.push({ kind: tool.kind, ms: known(tool.durationMs) ? tool.durationMs : 0, step: step.n, tool: tool,
          label: tool.name, approx: step.toolsApprox });
      });
    });
    return segments;
  }

  function htmlSwim(journal, harness) {
    var segments = segmentsOf(journal);
    var total = sum(segments.map(function (segment) { return segment.ms; }));
    if (!segments.length) { return ""; }
    var steps = {};
    stepList(journal).forEach(function (step) { steps[step.n] = step; });
    var labels = segments.map(function (segment) {
      var step = steps[segment.step];
      if (segment.kind === "model") {
        return segment.label + " · " + fmtMs(segment.ms) +
          (step && known(step.tokensIn) ? " · " + fmtK(step.tokensIn) + " tokens in, " + fmtK(step.tokensOut) + " out" : "");
      }
      return segment.label + " · " + fmtMs(segment.ms) + (segment.approx ? " (the tools of the step share the gap between two answers)" : "");
    });
    var body = segments.map(function (segment, index) {
      var width = total ? Math.max(1.4, segment.ms / total * 100) : 100 / segments.length;
      var cls = segment.kind === "model" ? "is-model " + harnessClass(harness) : "is-tool kind-" + segment.kind;
      return '<span class="bench-swim__seg ' + cls + '" style="width:' + num(width, 2) + '%" title="' + attr(labels[index]) + '">' +
        (segment.kind === "model" ? "" : icon(segment.kind)) + "</span>";
    }).join("");
    return '<div class="bench-swim" role="img" aria-label="' + attr("The time of the task, in order: " + labels.join("; ")) + '">' + body + "</div>" +
      '<div class="bench-swim__key">' +
      '<span class="bench-swim__key-item"><span class="bench-swim__chip is-model ' + harnessClass(harness) + '"></span> the model</span>' +
      ["bash", "read", "write", "edit", "search"].map(function (kind) {
        return '<span class="bench-swim__key-item"><span class="bench-swim__chip is-tool kind-' + kind + '"></span> ' + esc(kind) + "</span>";
      }).join("") + "</div>";
  }

  function htmlTool(tool) {
    var headline = toolHeadline(tool);
    var result = resultText(tool);
    var lines = result ? result.split("\n").length : 0;
    var long = result.length > 700 || lines > 14;
    var language = languageOf(tool);
    var colored = highlight(result, language);
    var permission = tool.permission
      ? '<span class="bench-tool__perm is-' + attr(tool.permission.effect) + '">' + icon("shield") + " " +
        esc(tool.permission.effect + (tool.permission.reply ? " " + tool.permission.reply : "")) + "</span>"
      : "";
    var state = tool.ok === null ? "" :
      '<span class="bench-tool__state ' + (tool.ok ? "is-ok" : "is-failed") + '">' + (tool.ok ? "ok" : "failed") + "</span>";
    var exit = known(tool.exit) ? '<span class="bench-tool__exit">exit ' + esc(tool.exit) + "</span>" : "";
    var time = known(tool.durationMs) ? '<span class="bench-tool__time">' + esc(fmtMs(tool.durationMs)) + "</span>" : "";
    var argumentsHtml = tool.args && typeof tool.args === "object"
      ? '<details class="bench-tool__args"><summary>the arguments</summary><pre class="bench-code">' + highlight(JSON.stringify(tool.args, null, 1), "json") + "</pre></details>"
      : "";
    var body = "";
    if (result) {
      var pre = '<pre class="bench-code bench-code--' + attr(language) + '">' + colored + "</pre>";
      body = long
        ? '<details class="bench-tool__result"><summary>the result · ' + lines + (lines === 1 ? " line" : " lines") + ", " + fmtBytes(result.length) +
          (tool.truncated ? ", truncated by the harness" : "") + '</summary>' + pre + "</details>"
        : '<div class="bench-tool__result">' + pre + "</div>";
    } else if (tool.ok === false) {
      body = '<p class="bench-tool__result bench-dim">no result</p>';
    }
    return '<article class="bench-tool bench-tool--' + attr(tool.kind) + '">' +
      '<header class="bench-tool__head">' + icon(tool.kind) + '<span class="bench-tool__name">' + esc(tool.name) + "</span>" +
      (headline ? '<code class="bench-tool__arg">' + esc(truncate(headline.replace(/\s+/g, " "), 180)) + "</code>" : "") +
      permission + state + exit + time + "</header>" + argumentsHtml + body + "</article>";
  }

  function htmlStep(entry, journal, harness) {
    if (entry.kind === "notice") {
      return '<aside class="bench-notice bench-notice--' + attr(entry.notice) + '">' + icon("warning") +
        "<span><strong>" + esc(NOTICE_TEXT[entry.notice] || entry.notice) + "</strong>" +
        (entry.text ? " " + esc(truncate(entry.text, 400)) : "") + "</span></aside>";
    }
    var step = entry;
    var offset = journal.t0 !== null && step.t0 !== null ? (step.t0 - journal.t0) / 1000 : null;
    var duration = step.toolsApprox
      ? fmtSec(step.modelMs / 1000) + " of model · " + fmtSec(step.toolsMs / 1000) + " until the next request"
      : fmtSec(step.modelMs / 1000) + " of model · " + fmtMs(step.toolsMs) + " of tools";
    var tokens = known(step.tokensIn) ? fmtK(step.tokensIn) + " in" + (known(step.tokensOut) ? " · " + fmtK(step.tokensOut) + " out" : "") : "no usage kept";
    var reasoning = step.reasoning.length
      ? '<details class="bench-step__reasoning"><summary>' + icon("reasoning") + " reasoning · " +
        sum(step.reasoning.map(function (text) { return text.length; })) + " characters</summary>" +
        step.reasoning.map(function (text) { return "<p>" + esc(text) + "</p>"; }).join("") + "</details>"
      : "";
    var text = step.text.length
      ? '<div class="bench-step__text">' + step.text.map(function (paragraph) { return "<p>" + esc(paragraph) + "</p>"; }).join("") + "</div>"
      : "";
    var finish = step.finish
      ? '<div class="bench-step__finish">' + icon("flag") + "<span>" + esc(truncate(step.finish, 1200)) + "</span></div>"
      : "";
    return '<section class="bench-step" id="bench-step-' + step.n + '" data-step="' + step.n + '">' +
      '<header class="bench-step__head"><span class="bench-step__n">' + step.n + "</span>" +
      '<span class="bench-step__time">' + (offset !== null ? "+" + fmtSec(offset) : "") + "</span>" +
      '<span class="bench-step__dur">' + esc(duration) + "</span>" +
      '<span class="bench-step__tokens">' + esc(tokens) + "</span></header>" +
      reasoning + text + step.tools.map(htmlTool).join("") + finish + "</section>";
  }

  function htmlRail(journal) {
    var list = stepList(journal);
    return '<nav class="bench-rail" aria-label="The steps of the task">' + list.map(function (step) {
      var kinds = step.tools.map(function (tool) { return tool.kind; });
      var iconKind = kinds.length ? kinds[0] : "reasoning";
      return '<a class="bench-rail__node" href="#bench-step-' + step.n + '" title="' + attr("step " + step.n + ": " + step.tools.length + " tools") + '">' +
        icon(iconKind) + "<span>" + step.n + "</span></a>";
    }).join("") + "</nav>";
  }

  function htmlJournal(journal, record, run) {
    var list = stepList(journal);
    var times = list.map(function (step) { return step.t0; }).filter(function (value) { return value !== null; });
    journal.t0 = times.length ? Math.min.apply(null, times) : null;
    var facts = [
      ["wall clock", fmtSec(record.wall_clock_seconds)],
      ["requests", known(record.model_requests) ? fmtInt(record.model_requests) : "—"],
      ["tools", known(record.tool_calls) ? fmtInt(record.tool_calls) : "—"],
      ["tokens in", known(record.input_tokens) ? fmtK(record.input_tokens) : "no journal"],
      ["tokens out", known(record.output_tokens) ? fmtK(record.output_tokens) : "—"],
      ["share read", known(record.result_share) ? fmtPct(record.result_share) : "not measured"]
    ].map(function (fact) {
      return '<div class="bench-fact"><span class="bench-fact__label">' + esc(fact[0]) + '</span><span class="bench-fact__value">' + esc(fact[1]) + "</span></div>";
    }).join("");
    var title = record.title || record.task;
    var file = record.journal || record.transcript;
    var download = file
      ? '<a class="bench-button bench-button--quiet" href="data/' + attr(run.run + "/" + file) + '" download="' + attr(file.split("/").pop()) + '">' +
        icon("download") + " " + esc(file.split("/").pop()) + "</a>"
      : "";
    var filters = list.some(function (step) { return step.reasoning.length; })
      ? '<button type="button" class="bench-chip" data-filter="reasoning">reasoning</button>' : "";
    var bar = '<div class="bench-journal__bar"><div class="bench-journal__title"><h3>' + icon("message") + " " + esc(title) + "</h3>" +
      "<p>" + harnessTag(record.harness) + " " + statusGlyph(record.status) + ' <span class="bench-dim">' + statusOf(record.status).name + " on " +
      esc(labelOfRun(run)) + (record.reason ? " — " + esc(record.reason) : "") + "</span></p></div>" +
      '<dl class="bench-facts">' + facts + "</dl>" +
      '<div class="bench-journal__actions"><span class="bench-chips" role="group" aria-label="What to show">' +
      '<button type="button" class="bench-chip is-on" data-filter="all">all</button>' +
      '<button type="button" class="bench-chip" data-filter="tools">tools</button>' + filters +
      '</span><span class="bench-chips"><button type="button" class="bench-chip" data-sessions-open title="The same task, both harnesses, side by side">' +
      icon("read") + " side by side</button></span>" + download + "</div></div>";
    if (!list.length) {
      return bar + '<p class="prose">The journal of this task holds no step. ' +
        (journal.text.trim() ? "It holds " + journal.events.length + " records." : "It is empty.") + "</p>" +
        (journal.text.trim() ? '<pre class="bench-code">' + esc(truncate(journal.text, 4000)) + "</pre>" : "");
    }
    return '<div class="bench-journal" data-filter="all">' + bar +
      '<div class="bench-journal__swim">' + htmlSwim(journal, record.harness) + "</div>" +
      (journal.kept && journal.kept.length ? '<p class="bench-note">' + esc(journal.kept.join(" ")) + "</p>" : "") +
      (journal.prompt ? '<details class="bench-prompt"><summary>the prompt the task gave</summary><pre class="bench-code">' + esc(journal.prompt) + "</pre></details>" : "") +
      '<div class="bench-journal__body">' + htmlRail(journal) +
      '<div class="bench-journal__steps">' + journal.steps.map(function (entry) { return htmlStep(entry, journal, record.harness); }).join("") + "</div></div>" +
      '<details class="bench-raw" data-raw><summary>' + icon("raw") + " the raw journal, " + fmtBytes(journal.text.length) + ", as the file holds it</summary>" +
      '<pre class="bench-code bench-code--raw"></pre></details></div>';
  }

  /* ------------------------------------------------------------ *
   * The sessions, side by side.  The same task ran on both
   * harnesses; the two journals stand in two panes that scroll
   * together, so the reasoning and the tools of one harness sit
   * beside the reasoning and the tools of the other, step against
   * step.
   * ------------------------------------------------------------ */

  function htmlSessionHead(record, run) {
    var file = record.journal || record.transcript;
    var download = file
      ? '<a class="bench-button bench-button--quiet" href="data/' + attr(run.run + "/" + file) + '" download="' + attr(file.split("/").pop()) + '">' +
        icon("download") + " " + esc(file.split("/").pop()) + "</a>"
      : "";
    var facts = [
      ["wall clock", fmtSec(record.wall_clock_seconds)],
      ["tokens", known(record.input_tokens)
        ? fmtK(record.input_tokens) + " in · " + (known(record.output_tokens) ? fmtK(record.output_tokens) : "—") + " out"
        : "no journal"]
    ].map(function (fact) {
      return '<span class="bench-session__fact">' + esc(fact[0]) + " <strong>" + esc(fact[1]) + "</strong></span>";
    }).join("");
    return '<div class="bench-session__head">' + harnessTag(record.harness) + statusGlyph(record.status) +
      '<strong class="bench-session__title">' + esc(record.title || record.task) + "</strong>" + facts + download + "</div>";
  }

  function htmlSessionJournal(journal, record, run, filter) {
    var list = stepList(journal);
    var times = list.map(function (step) { return step.t0; }).filter(function (value) { return value !== null; });
    journal.t0 = times.length ? Math.min.apply(null, times) : null;
    var file = record.journal || record.transcript;
    var url = file ? "data/" + run.run + "/" + file : null;
    var body = !list.length
      ? '<p class="prose">The journal of this task holds no step. ' +
        (journal.text.trim() ? "It holds " + journal.events.length + " records." : "It is empty.") + "</p>"
      : '<div class="bench-journal__swim">' + htmlSwim(journal, record.harness) + "</div>" +
        '<div class="bench-journal__body">' + htmlRail(journal) +
        '<div class="bench-journal__steps">' + journal.steps.map(function (entry) { return htmlStep(entry, journal, record.harness); }).join("") + "</div></div>";
    var raw = url && journal.text.trim()
      ? '<details class="bench-raw" data-raw data-text-key="' + attr(url) + '"><summary>' + icon("raw") +
        " the raw journal, " + fmtBytes(journal.text.length) + ', as the file holds it</summary><pre class="bench-code bench-code--raw"></pre></details>'
      : "";
    return '<div class="bench-journal" data-filter="' + attr(filter) + '">' + body + raw + "</div>";
  }

  /* ------------------------------------------------------------ *
   * The boot: the only part that touches the page.  It reads three
   * files first -- the index, the history, the task set -- and draws
   * what needs nothing else; then the records of the runs that keep
   * them; then the journal of one task.  What is drawn already stays
   * on the page while the rest arrives.
   * ------------------------------------------------------------ */

  function boot(window) {
    var document = window.document;
    var $ = function (id) { return document.getElementById(id); };
    var $all = function (selector, scope) { return Array.prototype.slice.call((scope || document).querySelectorAll(selector)); };
    var state = { runs: [], tasks: null, run: null, match: null, task: null, harness: null, records: {}, journals: {}, journal: null,
      sessionTask: null, sessionFilter: "all", sessionSeq: 0 };

    function load(url) {
      return new Promise(function (resolve, reject) {
        var request = new XMLHttpRequest();
        request.open("GET", url, true);
        request.onload = function () {
          if (request.status < 200 || request.status >= 300) { reject(new Error("HTTP " + request.status + " for " + url)); return; }
          resolve(request.responseText);
        };
        request.onerror = function () { reject(new Error("the network refused " + url)); };
        request.send();
      });
    }

    function loadJSON(url) {
      return load(url).then(function (text) {
        try { return JSON.parse(text); } catch (error) { throw new Error("bad JSON in " + url); }
      });
    }

    /* one cached read of a journal file; the single view and the two
     * panes of the side-by-side view share the cache */
    function journalText(record) {
      var file = record.journal || record.transcript;
      if (!file) { return Promise.resolve(""); }
      var url = "data/" + (record.run || state.run.run) + "/" + file;
      if (state.journals[url] !== undefined) { return Promise.resolve(state.journals[url]); }
      return load(url).then(function (text) {
        state.journals[url] = text;
        return text;
      }, function () {
        state.journals[url] = null;
        return null;
      });
    }

    function say(id, text) {
      var node = $(id);
      if (node) { node.innerHTML = '<p class="prose bench-error">' + esc(text) + "</p>"; }
    }

    /* A drawing that fails says so on the page: a reader who sees an
     * empty window learns nothing, and a reader who sees the error
     * learns where to look. */
    function confess(where, why) {
      var node = $(where) || $("bench-strip");
      var line = document.createElement("p");
      line.className = "prose bench-error";
      line.textContent = "The page could not draw this: " + (why && why.message ? why.message : String(why));
      if (node) { node.appendChild(line); }
    }
    window.addEventListener("unhandledrejection", function (event) {
      confess("bench-strip", event.reason);
    });

    function recordsOf(run) { return (run && state.records[run.run]) || []; }

    function runOf(id) {
      return state.runs.filter(function (candidate) { return candidate.run === id; })[0] || state.run;
    }

    /* The records a window shows: those of the selected run, and the
     * competitor's from its own latest run on the same set and model
     * when the selected run has no competitor.  A reader who opens the
     * newest run of Yeah still sees the side of pi that already ran. */
    function viewOf(run) {
      var mine = recordsOf(run);
      var match = state.match;
      var otherRun = null, otherName = null;
      if (run && !competitorsOf(run).length && match && match.other && match.yeah &&
          match.other.run.set === run.set && match.other.run.model === run.model && match.other.run.run !== run.run) {
        otherRun = match.other.run;
        otherName = match.other.side.harness;
      }
      var borrowed = otherRun ? recordsOf(otherRun).filter(function (record) { return record.harness === otherName; }) : [];
      var records = mine.concat(borrowed);
      return { records: records, otherRun: otherRun, otherName: otherName,
        sides: run ? run.sides.concat(otherRun ? [sideOf(otherRun, otherName)] : []) : [] };
    }

    function taskOrder() {
      return ((state.tasks && state.tasks.tasks) || []).map(function (task) { return task.id; });
    }

    function readState() {
      var query = {};
      String(window.location.search || "").replace(/^\?/, "").split("&").forEach(function (pair) {
        var parts = pair.split("=");
        if (parts[0]) { query[decodeURIComponent(parts[0])] = decodeURIComponent((parts[1] || "").replace(/\+/g, " ")); }
      });
      var run = state.runs.filter(function (candidate) { return candidate.run === query.run && candidate.source === "runner"; })[0];
      state.run = run || latestWithRecords(state.runs);
      state.match = matchUp(state.runs, state.tasks ? state.tasks.set : null);
      state.harness = query.harness || "yeah";
      state.task = query.task || null;
    }

    function writeState() {
      var pairs = [];
      if (state.run && state.run.run) { pairs.push("run=" + encodeURIComponent(state.run.run)); }
      if (state.task) { pairs.push("task=" + encodeURIComponent(state.task)); }
      if (state.harness) { pairs.push("harness=" + encodeURIComponent(state.harness)); }
      try { window.history.replaceState(null, "", "?" + pairs.join("&") + window.location.hash); } catch (error) { /* a file:// page keeps its address */ }
    }

    /* the default task of a run: the first one Yeah failed, else the first */
    function defaultTask() {
      var records = viewOf(state.run).records.filter(function (record) { return isYeah(record.harness); });
      var lost = records.filter(function (record) { return record.status === "failed"; })[0];
      return (lost || records[0] || {}).task || null;
    }

    function renderGlobal() {
      var runs = state.runs;
      if (!runs.length) { say("bench-strip", "No run is published yet."); return; }
      var match = state.match;
      $("bench-strip").innerHTML = htmlStrip(verdictOf(match));
      /* the header line says what the task set is; the page typed no count */
      var setSpan = document.querySelector("[data-bench-set]");
      var thresholds = document.querySelector("[data-bench-thresholds]");
      if (setSpan && state.tasks) {
        setSpan.textContent = String(state.tasks.set) + " · " + (state.tasks.tasks || []).length + " tasks";
      }
      if (thresholds && state.tasks) {
        thresholds.textContent = RENEWED[state.tasks.set]
          ? "thresholds: declared for " + state.tasks.set
          : "thresholds: declared for parity-set-v3, not renewed for " + String(state.tasks.set);
      }
      if (match.yeah && match.other) {
        var rows = measureRows([match.yeah.side, match.other.side], match.pool);
        $("bench-head").innerHTML = svgHeadToHead(rows, match);
        $("bench-radar-criteria").innerHTML = svgRadar(rows, "The shape of the same six measures", "The bars beside the dial carry the numbers.");
      } else {
        $("bench-head").innerHTML = '<p class="prose">No competitor has run on ' + esc(match.set || "this set") +
          ' yet, so there is nothing to put beside Yeah.</p>';
        $("bench-radar-criteria").innerHTML = match.yeah
          ? svgRadar(measureRows([match.yeah.side], match.pool), "The measures of the latest run of Yeah", "") : "";
      }
      $("bench-runs-table").innerHTML = htmlRunTable(runs, match);
      $("bench-earlier").innerHTML = htmlEarlier(runs, match);
      $("bench-runs").innerHTML = htmlRunCards(runs, state.run && state.run.run);
    }

    function renderRun() {
      var run = state.run;
      var view = viewOf(run);
      var records = view.records;
      $("bench-race-title").textContent = "The run of " + labelOfRun(run) + " on " + (run.set || "a set not named") + ", task by task" +
        (view.otherRun ? "; the lane of " + view.otherName + " is its own latest run on this set, " + labelOfRun(view.otherRun) : "");
      if (!records.length) {
        $("bench-race").innerHTML = '<p class="prose">The records of this run are not on the page.</p>';
      } else {
        var race = raceOf(records);
        /* the step chart earns its place only when a line leaves the top */
        $("bench-race").innerHTML = (raceHasStory(race) ? svgRace(race, labelOfRun(run)) : "") + htmlRace(race, run);
      }
      if (records.length) {
        $("bench-cost").innerHTML = svgCostStrips(records, {
          yeah: { side: yeahOf(run) },
          other: view.otherRun ? { side: sideOf(view.otherRun, view.otherName) } : null,
          sameRun: !view.otherRun
        }, view.otherRun ? "The dots of " + view.otherName + " are from its own latest run on this set, " + labelOfRun(view.otherRun) + "." : "") +
          htmlCost({ sides: view.sides });
        $("bench-taskdiff").innerHTML = svgTaskDiff(taskDiff(records, taskOrder()), {
          yeah: { run: run, side: yeahOf(run) },
          other: view.otherRun ? { run: view.otherRun, side: sideOf(view.otherRun, view.otherName) } : null,
          /* without a borrowed run the competitor's records are this run's own */
          sameRun: !view.otherRun
        });
        $("bench-categories").innerHTML = htmlCategories(categoryShares(records, state.tasks ? state.tasks.categories : []));
      } else {
        $("bench-cost").innerHTML = '<p class="prose">The records of this run are not on the page.</p>';
        $("bench-taskdiff").innerHTML = "";
        $("bench-categories").innerHTML = "";
      }
      $("bench-matrix").innerHTML = htmlMatrix(state.runs, state.tasks || { categories: [], tasks: [] }, state.records);
      $("bench-runs").innerHTML = htmlRunCards(state.runs, run.run);
    }

    function renderJournal(record, text, run) {
      var journal = journalOf(text);
      state.journal = journal;
      $("bench-journal").innerHTML = htmlJournal(journal, record, run || runOf(record.run));
    }

    function showJournal(record) {
      var run = runOf(record.run);
      writeState();
      var holder = $("bench-journal");
      var file = record.journal || record.transcript;
      holder.innerHTML = '<p class="prose bench-dim">Reading the journal of ' + esc(record.title || record.task) + "…</p>";
      if (!file) {
        renderJournal(record, "", run);
        return;
      }
      var url = "data/" + (record.run || run.run) + "/" + file;
      if (state.journals[url] !== undefined) {
        var cached = state.journals[url];
        if (cached === null) { holder.innerHTML = '<p class="prose">The journal of this task is no longer on the site: the journals of the older runs are pruned, and a summary lives forever.</p>'; return; }
        renderJournal(record, cached, run);
        return;
      }
      load(url).then(function (text) {
        state.journals[url] = text;
        if (state.task === record.task && state.harness === record.harness) { renderJournal(record, text, run); }
      }, function () {
        state.journals[url] = null;
        if (state.task === record.task && state.harness === record.harness) {
          holder.innerHTML = '<p class="prose">The journal of this task is no longer on the site: the journals of the older runs are pruned, and a summary lives forever.</p>';
        }
      });
    }

    function loadJournal() {
      var run = state.run;
      if (!state.task) { state.task = defaultTask(); }
      var records = viewOf(run).records;
      var record = records.filter(function (candidate) { return candidate.task === state.task && candidate.harness === state.harness; })[0];
      if (!record) {
        record = records.filter(function (candidate) { return candidate.task === state.task; })[0] ||
          records.filter(function (candidate) { return isYeah(candidate.harness); })[0];
        if (record) { state.harness = record.harness; state.task = record.task; }
      }
      var holder = $("bench-journal");
      if (!record) { holder.innerHTML = '<p class="prose">This run keeps no record of a task on the page.</p>'; return; }
      showJournal(record);
    }

    /* ---- the sessions window: two harnesses, one task, side by side ---- */

    function sessionApplyFilter(scope) {
      $all(".bench-journal", scope).forEach(function (journal) {
        journal.setAttribute("data-filter", state.sessionFilter);
        $all(".bench-step__reasoning", journal).forEach(function (details) {
          details.open = state.sessionFilter === "reasoning";
        });
      });
    }

    function sessionSyncPanes(scope) {
      var lock = false;
      var panes = $all(".bench-session__scroll", scope);
      panes.forEach(function (pane) {
        pane.addEventListener("scroll", function () {
          if (lock) { return; }
          lock = true;
          var full = pane.scrollHeight - pane.clientHeight;
          var ratio = full > 0 ? pane.scrollTop / full : 0;
          panes.forEach(function (other) {
            if (other !== pane) { other.scrollTop = ratio * (other.scrollHeight - other.clientHeight); }
          });
          lock = false;
        }, { passive: true });
      });
    }

    function renderSessions() {
      var holder = $("bench-sessions");
      if (!holder) { return; }
      var run = state.run;
      var records = viewOf(run).records;
      if (!records.length) {
        holder.innerHTML = '<p class="prose">This run keeps no record of a task on the page.</p>';
        return;
      }
      var harnesses = [];
      records.forEach(function (record) {
        if (harnesses.indexOf(record.harness) < 0) { harnesses.push(record.harness); }
      });
      var tasks = [];
      records.forEach(function (record) {
        if (tasks.some(function (task) { return task.id === record.task; })) { return; }
        tasks.push({ id: record.task, title: record.title || record.task });
      });
      if (!state.sessionTask || !tasks.some(function (task) { return task.id === state.sessionTask; })) {
        state.sessionTask = (state.task && tasks.some(function (task) { return task.id === state.task; })) ? state.task : tasks[0].id;
      }
      var select = '<label class="bench-session__pick">the task ' +
        '<select data-session-task>' + tasks.map(function (task) {
          return '<option value="' + attr(task.id) + '"' + (task.id === state.sessionTask ? " selected" : "") + ">" + esc(task.title) + "</option>";
        }).join("") + "</select></label>";
      var chips = '<span class="bench-chips" role="group" aria-label="What to show">' +
        ["all", "tools", "reasoning"].map(function (filter) {
          return '<button type="button" class="bench-chip' + (state.sessionFilter === filter ? " is-on" : "") +
            '" data-sfilter="' + filter + '">' + filter + "</button>";
        }).join("") + "</span>";
      holder.innerHTML = '<div class="bench-session__controls">' + select + chips +
        '<span class="bench-dim">the panes scroll together</span></div><div class="bench-session__panes"></div>';
      var panesHolder = holder.querySelector(".bench-session__panes");
      var sides = harnesses.slice(0, 2).map(function (harness) {
        return {
          harness: harness,
          record: records.filter(function (record) { return record.task === state.sessionTask && record.harness === harness; })[0] || null
        };
      });
      var seq = ++state.sessionSeq;
      Promise.all(sides.map(function (side) { return side.record ? journalText(side.record) : Promise.resolve(undefined); })).then(function (texts) {
        if (seq !== state.sessionSeq || state.run !== run) { return; }
        panesHolder.innerHTML = sides.map(function (side, at) {
          var text = texts[at];
          var inner;
          if (!side.record) { inner = '<p class="prose bench-dim">No journal for this task on this side.</p>'; }
          else if (text === null) {
            inner = '<p class="prose">The journal of this task is no longer on the site: the journals of the older runs are pruned, and a summary lives forever.</p>';
          } else {
            inner = '<div class="bench-session__scroll">' + htmlSessionJournal(journalOf(text || ""), side.record, runOf(side.record.run), state.sessionFilter) + "</div>";
          }
          var head = side.record ? htmlSessionHead(side.record, runOf(side.record.run)) : '<div class="bench-session__head">' + harnessTag(side.harness) + "</div>";
          return '<div class="bench-session" data-pane="' + attr(side.harness) + '">' + head + inner + "</div>";
        }).join("");
        sessionSyncPanes(panesHolder);
        sessionApplyFilter(panesHolder);
      });
    }

    function selectRun(id) {
      var run = state.runs.filter(function (candidate) { return candidate.run === id && candidate.source === "runner"; })[0];
      if (!run) { return; }
      state.run = run;
      state.task = null;
      state.harness = "yeah";
      writeState();
      state.sessionTask = null;
      loadRecords([run]).then(function () { renderRun(); loadJournal(); renderSessions(); });
    }

    function loadRecords(runs) {
      return Promise.all(runs.filter(function (run) { return run.source === "runner" && run.run && state.records[run.run] === undefined; }).map(function (run) {
        return loadJSON("data/" + run.run + ".json").then(function (records) {
          state.records[run.run] = records.map(function (record) {
            record.run = run.run;
            record.title = record.title || ((state.tasks && state.tasks.tasks || []).filter(function (task) { return task.id === record.task; })[0] || {}).title || record.task;
            record.category = record.category || ((state.tasks && state.tasks.tasks || []).filter(function (task) { return task.id === record.task; })[0] || {}).category;
            return record;
          });
        }, function () { state.records[run.run] = []; });
      }));
    }

    function wire() {
      $("main").addEventListener("click", function (event) {
        var side = event.target.closest("[data-sfilter]");
        if (side) {
          state.sessionFilter = side.getAttribute("data-sfilter");
          var holder = $("bench-sessions");
          if (holder) {
            $all(".bench-chip[data-sfilter]", holder).forEach(function (chip) { chip.classList.toggle("is-on", chip === side); });
            sessionApplyFilter(holder);
          }
          return;
        }
        var together = event.target.closest("[data-sessions-open]");
        if (together) {
          state.sessionTask = state.task;
          renderSessions();
          var sessionsWindow = $("sessions");
          if (sessionsWindow) { sessionsWindow.scrollIntoView({ behavior: "smooth", block: "start" }); }
          return;
        }
        var filter = event.target.closest("[data-filter]");
        if (filter) {
          var journal = filter.closest(".bench-journal");
          var wanted = filter.getAttribute("data-filter");
          journal.setAttribute("data-filter", wanted);
          Array.prototype.forEach.call(journal.querySelectorAll("[data-filter]"), function (chip) {
            chip.classList.toggle("is-on", chip === filter);
          });
          /* the reader who asks for the reasoning gets it open */
          Array.prototype.forEach.call(journal.querySelectorAll(".bench-step__reasoning"), function (details) {
            details.open = wanted === "reasoning";
          });
          return;
        }
        var run = event.target.closest("[data-run]");
        if (run) { selectRun(run.getAttribute("data-run")); return; }
        var open = event.target.closest("[data-journal]");
        if (open) {
          var parts = String(open.getAttribute("data-journal")).split("|");
          var target = state.runs.filter(function (candidate) { return candidate.run === parts[0]; })[0];
          if (!target) { return; }
          /* a record the window already shows opens where it is: the
           * competitor's record of another run does not pull the page
           * into that run */
          var shown = state.run ? viewOf(state.run).records.filter(function (candidate) {
            return (candidate.run || state.run.run) === parts[0] && candidate.task === parts[1] && candidate.harness === (parts[2] || "yeah");
          })[0] : null;
          if (shown) {
            state.task = shown.task;
            state.harness = shown.harness;
            state.sessionTask = shown.task;
            showJournal(shown);
            renderSessions();
            var pane = $("journal");
            if (pane) { pane.scrollIntoView({ behavior: "smooth", block: "start" }); }
            return;
          }
          state.task = parts[1];
          state.harness = parts[2] || "yeah";
          var go = function () {
            if (state.run !== target) { state.run = target; renderRun(); }
            loadJournal();
            state.sessionTask = state.task;
            renderSessions();
            var window_ = $("journal");
            if (window_) { window_.scrollIntoView({ behavior: "smooth", block: "start" }); }
          };
          if (state.records[target.run] === undefined) { loadRecords([target]).then(go); } else { go(); }
          return;
        }
      });
      $("main").addEventListener("change", function (event) {
        var pick = event.target.closest ? event.target.closest("[data-session-task]") : null;
        if (pick) { state.sessionTask = pick.value; renderSessions(); }
      });
      $("main").addEventListener("toggle", function (event) {
        var raw = event.target;
        if (!raw.matches || !raw.matches("details[data-raw]") || !raw.open || raw.getAttribute("data-filled")) { return; }
        raw.setAttribute("data-filled", "1");
        var pre = raw.querySelector("pre");
        var key = raw.getAttribute("data-text-key");
        var text = key !== null && state.journals[key] !== undefined ? state.journals[key] : (state.journal ? state.journal.text : undefined);
        if (pre && typeof text === "string") { pre.textContent = text; }
      }, true);
    }

    var guarded = function (id, draw) {
      return function (value) {
        try { return draw(value); } catch (why) { confess(id, why); return null; }
      };
    };

    Promise.all([
      loadJSON("data/index.json"),
      loadJSON("data/history.json").catch(function () { return { runs: [] }; }),
      loadJSON("data/tasks.json").catch(function () { return null; })
    ]).then(guarded("bench-strip", function (loaded) {
      state.tasks = loaded[2];
      state.runs = allRuns(loaded[0], loaded[1]);
      readState();
      renderGlobal();
      wire();
      var wanted = state.runs.filter(function (run) { return run.source === "runner" && run.run; });
      if (state.match && state.match.other && wanted.indexOf(state.match.other.run) < 0) { wanted.push(state.match.other.run); }
      return loadRecords(wanted).then(guarded("bench-race", function () {
        renderRun();
        loadJournal();
        renderSessions();
      }));
    })).catch(function (why) {
      say("bench-strip", "The runs could not be read: " + (why && why.message ? why.message : why) + ". The data itself is plain JSON under data/.");
    });
  }

  /* what a check may hold to what it says */
  api = {
    esc: esc, attr: attr, num: num, known: known, fmtInt: fmtInt, fmtK: fmtK, fmtSec: fmtSec, fmtMs: fmtMs,
    fmtPct: fmtPct, fmtDate: fmtDate, fmtVersion: fmtVersion, fmtBytes: fmtBytes, median: median, sum: sum,
    statusOf: statusOf, ran: ran, isYeah: isYeah, harnessOrder: harnessOrder, kindOfTool: kindOfTool,
    allRuns: allRuns, fromIndex: fromIndex, fromHistory: fromHistory, sideFromFields: sideFromFields, sideOf: sideOf, yeahOf: yeahOf, competitorsOf: competitorsOf,
    labelOfRun: labelOfRun, categoryShares: categoryShares, categorySummary: categorySummary,
    raceOf: raceOf, cumulative: cumulative, verdictOf: verdictOf, latestWithRecords: latestWithRecords,
    svgRadar: svgRadar, svgRace: svgRace, svgCostStrips: svgCostStrips, logTicks: logTicks, niceTicks: niceTicks,
    svgHeadToHead: svgHeadToHead, svgTaskDiff: svgTaskDiff, taskDiff: taskDiff, taskCount: taskCount,
    matchUp: matchUp, measureRows: measureRows, MEASURES: MEASURES, raceHasStory: raceHasStory, labelOfRunId: labelOfRunId,
    htmlRunTable: htmlRunTable, htmlEarlier: htmlEarlier, htmlCategories: htmlCategories, onStandingSet: onStandingSet,
    htmlRace: htmlRace, htmlCost: htmlCost, htmlRunCard: htmlRunCard, htmlRunCards: htmlRunCards,
    htmlStrip: htmlStrip, htmlMatrix: htmlMatrix, htmlSwim: htmlSwim, htmlJournal: htmlJournal,
    parseJournal: parseJournal, journalOf: journalOf, stepList: stepList, resultText: resultText,
    toolHeadline: toolHeadline, languageOf: languageOf, highlight: highlight, icon: icon, statusGlyph: statusGlyph,
    segmentsOf: segmentsOf, boot: boot
  };

  root.YeahBench = api;
  if (typeof module !== "undefined" && module.exports) { module.exports = api; }
  if (root && root.document && root.document.getElementById("bench-root")) { boot(root); }
})(typeof window !== "undefined" ? window : globalThis);
