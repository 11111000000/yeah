# The benchmark of Yeah

This directory holds the measurement apparatus of `docs/PLAN.md` §16.7: a task
set of work a person actually asks an agent for, and a runner that gives the
same tasks to Yeah and to any other harness, and writes down what happened.

It is development-only infrastructure.  Nothing under `lib/` requires it, the
package does not ship it, and no existing test depends on it.  It never
changes the behaviour of Yeah.

## What is here

| Path | What it is |
|---|---|
| `manifest.el` | the task set: the single place the runner reads the tasks from |
| `run-bench.el` | the runner: the self-check and the measurement |
| `export-site.el` | the exporter: publishes one run to `site/benchmark/data/` |
| `measure-the-context.el` | the measure of the payload of one request: the static part of a request and the transcript of every request of the live runs, replayed through the code of the kernel |
| `tasks/<id>/task.md` | the title, the exact prompt, and what "done" means |
| `tasks/<id>/setup/` | the files copied into the workspace before the run |
| `tasks/<id>/check.sh` | the command that judges the task, run in the workspace |
| `results/<run>.jsonl` | the records of a run, one JSON line per task and harness (not in git) |
| `results/<run>.meta.json` | the header of a run: when it ran, on which version of Yeah, on which set, on what each harness ran (not in git) |
| `results/<run>/sessions/` | the journals of the Yeah harness and the transcripts of the external one (not in git) |

The task set of twenty-seven tasks covers reading and aggregation (including
a unified diff of about 500 KB), code changes and tests, commands and
failures (including a tree of background processes a run must stop and a
command whose output floods), documentation and context recall, Emacs
introspection, skills, answers in the person's language (a Russian
question answered in Russian), and best-effort reads of corrupted input.  The `use-a-skill` task checks that the agent
activates the matching Agent Skill and follows the read-only reference that
defines the report.  Every task carries exactly one category of the closed
list `yeah-bench-categories` of the manifest — `read`, `command`, `edit`,
`docs`, `emacs`, `skill`, `language` — and the manifest names its set
(`yeah-bench-set-id`, `parity-set-v4`): the page of the benchmark draws a
chart by category and labels every run by its set, and the self-check
refuses a task whose category is not in the list.

## How to run it

```sh
./scripts/dev bench          # the self-check: no model, no credentials, no network
./scripts/dev bench --run    # the measurement: needs credentials, or a comparable harness

# a comparison: Yeah and pi on the same model and the same account
YEAH_TEST_KEY=… YEAH_TEST_HOST=api.z.ai YEAH_TEST_MODEL=glm-5.3-flash \
YEAH_TEST_ENDPOINT=/api/paas/v4/chat/completions \
YEAH_BENCH_EXTERNAL_COMMAND='pi -p --no-session --mode json --model zai_coding/glm-5.3-flash %prompt%' \
YEAH_BENCH_EXTERNAL_NAME=pi YEAH_BENCH_NOTE='what this run is' ./scripts/dev bench --run
```

The same thing without the wrapper:

```sh
emacs -Q --batch -L lib -l bench/run-bench.el -- --self-check
emacs -Q --batch -L lib -l bench/run-bench.el -- --run
```

## How to publish a run to the site

The page `site/benchmark/` renders its numbers from
`site/benchmark/data/`, and the exporter fills that directory from a
run's results:

```sh
./scripts/dev bench --export RUN-ID [--model MODEL] [--set SET] [--cap N]
```

It writes `data/index.json` (the published runs, newest first, each
carrying what the header of the run says and, under `sides`, what each
harness did), `data/RUN-ID.json` (the records of the run, one per line,
in the order the runner wrote them, each naming its journal or its
transcript), `data/RUN-ID/sessions/` (the journals of the Yeah harness as
they are, and the journals an external harness prints without the events
that repeat others) and `data/tasks.json` (the task set, read from the
manifest).  It also rewrites the static picture of the page — the region
of `site/benchmark/index.html` between the marks
`<!-- bench-snapshot:begin -->` and `<!-- bench-snapshot:end -->`: the
latest full run of Yeah beside the latest full run of each competitor on
the same set and model, in numbers, with a glyph per task and harness and
the table of the runs — which is what a reader without JavaScript sees.
When Yeah ran alone in its newest run, the picture keeps the latest run
of the competitor and says that the two were measured in different runs;
a spot run of one task is not what the picture opens on.  The model and the set come from
the header of the run; a run older than the header takes them from
`--model` and `--set`, and the version of Yeah is read back out of git at
the instant of the run — the entry of the index says so with
`"header": false`.

`data/history.json` is not written by the exporter.  It holds the runs
whose records are gone — the pilots and the six comparisons of
2026-12-07 — transcribed from `docs/LIVE-EVIDENCE.md`, each with its
source, and nothing beyond what the source states.  An entry may carry
`left`, the day the owner removed the provider of its model from Yeah:
the page marks the model as left where its name stands, so that a reader
does not take the model of a past run for the model of today.

The export is idempotent — the same run writes the same bytes — and the
journals of the older runs are pruned beyond the newest `--cap` (three
by default); a summary lives forever, a journal is a recent artifact.  A
null stays a null: a value the runner did not measure is never written as
a string, a zero or a guess.  A journal or a transcript that carries a
value the environment holds under the name of a key is refused before it
reaches the data.  Committing `data/` is the publication: the Pages
workflow deploys `site/**` as it is.

## The fairness of the apparatus

A measurement that hurts one of the participants because of the apparatus says
nothing about the agents.  Two rules are therefore built into the runner:

- **A harness is offered exactly the tools it may use.**  The Yeah harness is
  announced the permitted tools and nothing else.  A model that is offered a
  tool the permission layer refuses spends its turns on refusals, and the
  measurement would then say more about the harness than about the agent.
- **A harness gets the end of its standard input at once.**  The external
  harness is run with `< /dev/null`.  A harness that reads its input waits for
  the end of the pipe, and the pipe of the runner never ends: it would wait
  for the whole turn timeout and be counted as a failure it never had a chance
  to avoid.

Both rules were found by the pilot of 2026-11-15 and were fixed before the
numbers of that pilot were taken.

The prompt of a task holds the literal text `%workspace%`.  The runner
replaces it with the absolute path of the task workspace before the prompt
reaches any harness, so that every harness gets an absolute path and the task
stays reproducible.  Every other character of the prompt is the person's own
text.

## The environments

| Variable | Meaning |
|---|---|
| `YEAH_TEST_KEY` | the provider key of the Yeah harness; without it the task is `skipped: no provider` |
| `YEAH_TEST_HOST` | the provider host, for example `api.z.ai` |
| `YEAH_TEST_MODEL` | the model of the Yeah harness; the default is the cheap model `glm-5.3-flash`, and the runner refuses a measurement on a different model unless the owner names it for that run |
| `YEAH_BENCH_MODEL_NAMED_BY_OWNER` | set it to name a model other than `glm-5.3-flash` for one run; the decision of 2026-12-08 leaves the cheap model as the standing model of every live test |
| `YEAH_TEST_ENDPOINT` | the chat endpoint of the provider, by default `/v1/chat/completions`; a provider whose OpenAI API lives under another path (`api.z.ai` serves `/api/paas/v4/chat/completions`) names it here |
| `YEAH_BENCH_EXTERNAL_COMMAND` | the command template of the external harness |
| `YEAH_BENCH_EXTERNAL_NAME` | the label of the external harness in the results (default `external`) |
| `YEAH_BENCH_TASKS` | the tasks of the measurement, comma separated; every task of the set when it is not set |
| `YEAH_BENCH_GPTEL_PATH` | the directory gptel is installed in — the Yeah harness reaches the provider through gptel, and gptel is not part of this repository |

The Yeah harness drives Yeah through its own headless path, the way
`tests/live/live-coding-task.el` does: the real tools, a real session, a real
journal, and the provider credentials of the environment.  The journal of a
Yeah run is written next to the results, under `results/<timestamp>/sessions/`.

A comparable harness (opencode, pi, or anything else) is installed and
configured by the person who owns the benchmark, not by this repository.
Give the runner a command template and it runs that command in the workspace
of the task:

```sh
export YEAH_BENCH_EXTERNAL_COMMAND="opencode run --cwd %workspace% %prompt%"
export YEAH_BENCH_EXTERNAL_NAME="opencode"
./scripts/dev bench --run
```

The template knows two placeholders: `%workspace%`, the absolute path of the
task workspace, and `%prompt%`, the prompt of the task.  Both are quoted for
the shell, so a prompt with spaces or quotes is safe.  The command runs with
the task workspace as its working directory.  The first word of the template
is the executable: when it is not installed, every task of that harness is
recorded as `not-available`, never as a pass and never as a failure of the
agent.

## The statuses

| Status | Meaning |
|---|---|
| `passed` | the harness ran and the check of the task exited 0 |
| `failed` | the harness ran and the check of the task exited non-zero |
| `blocked` | the harness ran, but the provider stopped the run — overload, the network, or the balance of the account — so the agent was never measured; it is neither a pass nor a failure of the agent |
| `skipped` | the harness could not run for a reason that is not the task's fault, for example `no provider` |
| `not-available` | the harness or the check is not installed or cannot run |

The runner never invents a pass.  A harness that could not run is `skipped` or
`not-available`, with the reason in the record; a harness whose run the
provider stopped is `blocked`, whatever its check said.  The self-check
enforces both rules: it runs the Yeah harness without credentials and fails
when a record says `passed`, and it reads a journal whose provider failed
and fails when the row does not answer `blocked`.

## The results

Every run writes one JSON line per (task, harness) to
`results/<timestamp>.jsonl`, prints a comparison table, and writes the
header of the run to `results/<timestamp>.meta.json`:

```json
{"task":"read-answer","harness":"yeah","status":"skipped","check_exit":null,"reason":"no provider","input_tokens":0,"output_tokens":0,"tool_calls":0,"model_requests":0,"result_share":null,"wall_clock_seconds":0.0,"started_at":"2026-12-25T13:40:05Z","check_seconds":null,"journal":null,"transcript":null}
```

The fields are the task, the harness, the status, the exit code of the check
(`null` when the check did not run), a short reason, and what the run cost:
the input and the output tokens, the number of the calls of the tools, the
number of the requests to the model, the share of the result that reached the
model and the wall-clock of the harness.  The cost
is read from the journal of the run; a run that wrote no journal — a harness
that could not run — costs nothing, and the fields of the cost are zero.  The
share `result_share` is the number of the characters of the results of the
tools that the model read, over the number of the characters of the results
that the journal holds: a result that fits into the limit of the context is
read whole, and a longer one is read folded, with its beginning and with its
end.  The marker of the fold counts in the numerator, so the number is an
upper bound of the share of the result itself, and it is `null` for a harness
whose journal the runner does not read and for a run that returned no result
of any tool.  (Until wave i250 the reader computed the share inside its loop
and threw it away: every published record said `null`.  The byte-compiler
had said so — *value from call to `/` is unused* — and nobody compiled the
bench.)  The record also says when the task started (`started_at`, an
instant in UTC) and how long the check of the task took (`check_seconds`,
`null` when the check did not run): the wall-clock of the harness and the
time of the check are two different things, and a run that goes task by
task can be placed on a line of time only with the first.  `journal` names
the journal of the record under the sessions of the run: the journal the
Yeah harness writes, or the journal an external harness prints as JSON
lines — `pi` does, with `--mode json`, and the runner reads its tokens,
its requests and its calls of tools the same way it reads the journal of
Yeah (the end of a message of the assistant is a request, the end of an
execution of a tool is a call).  A harness that prints prose gets a
`transcript` instead — its output as it printed it, which nobody parses —
and its tokens and its calls are not known, which the record says with
zeros and a share of `null`.  Both are `null` for a harness that did not
run.  The table is the same information, for the eye.

The header of the run (`<timestamp>.meta.json`) says what a reader needs
before comparing two runs: the id of the run, when it started and when it
ended (`finished_at` stays `null` for a run that died on the way — the
header is written before the first task and again after the last one), the
version of Yeah (`yeah_version`) and the revision it ran at (`yeah_commit`;
`yeah_dirty` is true when the tree had uncommitted changes), the version of
Emacs, the id of the task set, the number of the tasks, what each harness
ran on, and the note of the run.  The Yeah harness names its model, its
host, its endpoint and its dialect; an external harness keeps its
configuration to itself — the header records the first word of its command
and that the runner reads no journal of it — because the model of the
external harness is the business of the person who configures it, and a
command template may carry a key.  The header never carries a key.  The
note is the person's: `YEAH_BENCH_NOTE` in the environment of the run, and
it travels to the site, so it names no secret either.

## The thresholds

The owner delegated the choice on 2026-12-07, renewed it for the second set
on 2026-12-11 and for the third set the same day; the thresholds are
declared (recorded as the judgment
claim `the-owner-set-the-parity-threshold-v3`, the whole rule in
`docs/PLAN.md` §13):

- **The standing set** is the twenty-seven tasks of `manifest.el` of
  2026-12-20, `parity-set-v4`.  A changed set is a new version, and no
  comparison ever mixes versions; the comparisons of `parity-set-v1` and
  `parity-set-v3` stay what they were, comparisons of their day.
- **A comparison is valid** only on the same model and endpoint on both
  sides, with at least sixteen of the twenty-seven tasks actually run on
  each side.  An invalid comparison is reported as invalid-for-parity.
- **Parity holds** when Yeah passes at least 20 of 24 tasks and at least
  one task fewer than the comparator.
- **The noise rule:** a raw difference of two tasks or fewer in either
  direction does not decide.  The comparison repeats to three independent
  runs; the aggregate floor is sixty of seventy-two, within three tasks
  of the comparator's aggregate.
- **Cost is a separate verdict:** a median wall clock or median tokens per
  passed task above twice the comparator's median is recorded as a
  `cost-flag`, never as a parity failure.
- `result_share` is measured and reported with no threshold.

The runner itself still reports measurements and computes no verdict: the
procedure above is applied to a published comparison, and the exit code of a
run says that the apparatus did its work, not that parity holds.  The floors
above were declared for `parity-set-v3` and are the owner's to renew when a
set changes; until they are renewed for the standing set, parity is not
claimed anywhere.

The green verdict of the math-coding map says nothing about these
measurements.  The benchmark is outside the claim map, like the live tests:
the map cannot speak for it, and a benchmark result cannot speak for the map.

## What the self-check does not prove

The self-check proves that the task set is well formed, that every check
fails before the work, and that the runner does not invent a pass for a
harness that could not run.  It does not prove that a task is solvable, that
the prompt is unambiguous, or that a check accepts every reasonable solution:
it needs a model for that.  A check that always failed would pass the
self-check; the honest way to find such a check is to solve the task by hand
and to see that the check turns green.
