# ELISP_BEST_PRACTICES — Yeah v0.1.0-alpha

> Conventions for writing kernel Elisp in this repository. Each rule says
> what to do and, where the rule was learned the hard way, why.
>
> §11 is the trap log: recurring Elisp and packaging errors with minimal
> reproducers. Every entry is added in the same commit that surfaces the
> trap.

## §1. The kernel stays small and Elisp-only

§1.1 — **byte-compile clean.** Every file under `lib/` must byte-compile
with no errors and no warnings under `./scripts/dev byte-compile-all`.
A warning is a failure: the check greps for `Warning:` and refuses.

§1.2 — **one feature per file.** Each `lib/yeah-*.el` provides exactly
one feature, matching the file name. `(require 'yeah-acp)` loads
`lib/yeah-acp.el`. No cross-file `defun` is allowed; only
`(defun yeah-acp-foo …)` or fully-qualified helpers.

§1.3 — **no `require` cycles.** Cycles in the require graph are
forbidden. The graph is visible in `lib/` and in `spec.json`, where each
claim names the files it is about.

## §2. Naming

§2.1 — **prefix `yeah-` on public symbols.** Internal helpers may use
`--` (e.g. `yeah--state-default`), but anything that could be called from
another module uses a single dash.

§2.2 — **defclass slot names use `:kebab-case`.** The plist keyword and
the reader accessor both use `:kebab-case`. `cl-defstruct` is preferred
for records, and `eieio` only for inheritance.

§2.3 — **records are `cl-defstruct` with `:conc-name yeah-x-`.** This
gives `yeah-x-foo` accessors without `defclass` ceremony.

## §3. Errors

§3.1 — **domain errors are `(user-error …)`.** Tool rejections,
permission declines and input validation failures use `user-error`: the
model sees them as a structured tool failure.

§3.2 — **never `(error …)` for expected user-visible conditions.**
Reserve `error` for actual bugs. Anything that "the user could have done
differently" is `user-error`.

§3.3 — **wrap `cl-loop` and `dolist` in `condition-case`.** A tool body
must never let an exception escape; the wrapper catches `error`,
`user-error` and `(signal 'cl-assertion-failed …)` explicitly.

## §4. Process / IO

§4.1 — **use `make-process` for any subprocess.** Never call
`shell-command`, `async-shell-command` or `call-process` from inside a
tool body. The kernel's process table is a single source of truth for
live subprocesses.

§4.2 — **filters return either a string or an `(error …)` form.** The
sentinel `'(error "...")` is the only way a `:filter` function reports
failure; this is the convention used by `jsonrpc.el`.

§4.3 — **set `:coding` to `'(utf-8 . utf-8)` for any process that may
carry non-ASCII output.** The default Emacs coding on many platforms is
`iso-latin-1`, and that is the wrong default for LLM output.

## §5. JSON

§5.1 — **use `json-parse-string` and `json-serialize`.** The built-in
JSON parser handles our use cases. `jsonrpc.el` exposes its own plist
shape, but inside Yeah plists are fine — we convert to and from alists at
the wire boundary only.

§5.2 — **JSON keys are `kebab-case` over the wire and in Elisp.** No
camelCase at any layer. This is the convention that matches the ACP and
MCP wire shape and avoids constant re-keying at the boundary.

§5.3 — **`json-parse-string` with `:object-type 'plist` produces keyword
keys, at every level.** `(plist-get parsed :result)` is right;
`(plist-get parsed 'result)` is nil, and so is a nested lookup with a
plain symbol. The same holds for the alist object type: its keys are
symbols, so `(assoc 'examples json)` is right and `(assoc "examples" json)`
is nil.

## §6. Tests and checks

§6.1 — **ERT tests live in `tests/unit/test-*.el`.** The file name is
`test-<module>.el`, and the test symbols are named
`yeah-<module>-<aspect>-<case>`.

§6.2 — **the canaries live in `tests/checks/` and they must fail today,
or fail when the subject is broken.** A unit test asserts that a module
behaves; a check asserts that the module is what the specification says
it is, and it is bound to a claim in `spec.json`. The control of a claim
is the command that breaks the subject and must make the check go red; a
control that has never bitten proves nothing, and the map says so.

§6.3 — **a check that fails by crashing is not a check that bites.** The
method reads the exit code of a check under its control: `1` means the
check bit, `0` means the check cannot see the subject, and anything else
(exit `2`, `3`, `127`, or an Emacs batch that dies with `255`) means the
check did not run. Break the subject so that the *assertion* fails, not
so that the file stops being readable.

## §7. Performance

§7.1 — **don't optimise until the map is green.** Premature optimisation
in `lib/` is forbidden: the kernel is small, and a fast module that is
not the module the claims are about is a loss.

§7.2 — **measure with `elp` or `benchmark-run`.** Wrap optimisation
candidates in `(benchmark-run 1000 …)` and record the result; the
load-bearing number is the regression, not the absolute time.

## §8. JSON-RPC / ACP / MCP

§8.1 — **the `jsonrpc.el` connection object is the only thing that
crosses the ACP / MCP boundary.** Do not write `(make-network-process …)`
directly to talk to a remote agent; route through
`jsonrpc-process-connection`.

§8.2 — **`emacsclient` calls go through `make-process`, not through
`call-process`.** Even a one-shot `emacsclient -e '(…)'` is a
`:coding`/`utf-8` trap if you let `call-process` coerce the output;
`make-process` + `:filter` gives the result string back in the buffer you
control.

## §9. Concurrency

§9.1 — **the main loop never waits.** This is the rule that everything
else in this section serves. A wait is a process filter, a timer, or a
state of the machine — never a call that blocks the loop. The person
using Emacs must be able to keep typing while the agent works, whether
the agent runs in their session or in its own.

§9.2 — **threads are for waiting, not for isolation.** Emacs has real
threads, and `lexical-binding` is `t` by default since Emacs 30, so
lexical variables are private to a thread while globals stay shared. Use
a thread for a slow read or a slow process. Do not use one to isolate
the agent: a thread shares the address space, sees the buffers and the
secrets of the person, and a crash in it takes the editor down.

§9.3 — **isolation is a process, and the process is another Emacs.**
Heavy work, work that must not touch the person's session, and work
that runs unattended belong in a separate Emacs. Emacs already speaks to
another Emacs over `emacsclient`, so the second process can act on the
first one's buffers — as a tool, not as a trespass.

§9.4 — **do not plan on the branch API.** `make-branch`,
`clone-branch` and `terminate-branch` were in Emacs 29 and are **not in
Emacs 30** — verified on the Emacs 30.2 this repository targets. A plan
that depends on them is a plan on an API that does not exist.

§9.5 — **accept-process-output is the only blocking call.** All
subprocess IO returns to the loop through a process filter; the loop
itself never blocks on user input — that is the `awaiting-user-input`
state.

## §10. The method

§10.1 — **the specification is `spec.json`, the plan is `waves/*.json`,
and the evidence is what the checks produce.** There is no decision
corpus: a record of what changed lives in git, and a rule lives while its
subject lives.

§10.2 — **every claim carries a control, and the control is a command
that breaks the subject.** A claim without a control is not refused, but
the map says that its check is not proven able to fail. Declare it
anyway: the map shows whose check has been shown to fail and whose has
not.

§10.3 — **the uncertainty budget is finite and visible.** Three
unanswered claims at a time is the price this project agreed to pay. When
it is spent, the options are to find a check, to ask for authority, or to
stop.

§10.4 — **the exit codes are the method's scale.** `0` pass, `1` fail,
`2` blocked (input error), `3` unknown. `unknown` is never read as
success, and a waived claim is never read as a passing one.

## §11. Trap log (Elisp)

> Each entry is added in the same commit that surfaces the trap; the date
> is the commit date.

### §11.1 — know whether a variable is special before choosing `let` or `setq`

- **Date:** clarified on 2026-11-10 while making gptel requests private.
- **Rule:** `let` dynamically rebinds a special variable (one defined by
  `defcustom` or an initialized `defvar`) and restores its previous value on
  exit. This is the correct way to scope configuration without mutating
  global state. gptel explicitly documents it for `gptel-backend`,
  `gptel-model`, `gptel-use-tools` and `gptel-use-context`.
- **Trap:** an uninitialized forward declaration such as `(defvar x)` must
  not be relied on to make test/fake bindings special in every context.
  Declare external variables with an initial value, for example
  `(defvar gptel-model nil)`, when the local module needs dynamic bindings
  before the real library is loaded. `special-variable-p` can verify the
  declaration; tests should also verify the observed value.
- **Do not** replace request-local `let` bindings with global `setq`: that
  leaks configuration into unrelated sessions. Use `setq` only when global
  mutation is actually intended.

### §11.2 — a stale `.elc` shadows a newer `.el`, and Emacs says so while doing it

- **Date:** 2026-11-09 (the math-coding v4 migration)
- **Symptom:** a check that is supposed to fail on a modified source
  passes, and the tree prints
  ```
  Source file ‘…/lib/yeah-tools.el’ newer than byte-compiled file; using older file
  ```
- **Cause:** Emacs loads the byte-compiled file when it exists, even when
  the source is newer. `batch-byte-compile` writes `lib/*.elc` next to the
  sources, so after the first byte-compilation the tests test yesterday's
  code. Every claim whose control modifies a source is blind to it.
- **Fix:** the bytecode is a build artefact, not part of the tree.
  `./scripts/dev` removes `lib/*.elc` before it loads anything, and
  `byte-compile-all` removes it after compiling.
- **Convention:** a check that modifies a source and runs the tests
  proves nothing until the bytecode is gone.
  This bites the ad-hoc control proof too: `cp -r` of a payload carries
  its `.elc`, and the emacs verifier loads the copied bytecode, not the
  `sed`-edited `.el` -- delete `*.elc` from the copy (or bind
  `load-prefer-newer`) before the verifier runs (2026-12-29, the
  scroll-hints control copy answered green on stale bytecode).  The
  standing `check-every-control-reaches-its-subject` copies only the
  named `.el` and diffs its bytes, so it is not exposed; the exposure is
  the script that copies a whole tree and then loads it.

### §11.3 — `write-region` appends whenever `APPEND` is non-nil

- **Date:** 2026-11-09 (the math-coding v4 migration)
- **Symptom:** a control that replaced `'append` with `'overwrite` did not
  truncate the file, and the check that reads the file passed anyway.
- **Cause:** the fourth argument of `write-region` is "append to existing
  file contents **if any**" when it is non-nil. Both `'append` and
  `'overwrite` are non-nil, so both append. Only `nil` truncates.
- **Fix:** pass `nil` to overwrite.
- **Convention:** a control must be read against the documentation of the
  function it breaks, not against what its name suggests.

### §11.4 — `json-parse-string` with `:object-type 'plist` gives keyword keys

- **Date:** 2026-11-09 (the math-coding v4 migration)
- **Symptom:** `(plist-get parsed 'result)` is nil while the parsed value
  prints as `(:result …)`.
- **Cause:** the object type `plist` symbolises the keys of every object,
  at every level, including nested ones. A plist printed as `(:a (:b 2))`
  and an alist printed the same way are different values.
- **Fix:** use keywords with `plist`, symbols with `alist`.
- **Convention:** when a lookup on a parsed document returns nil, print
  the value before changing the code.

### §11.5 — a check that dies with 255 has not bitten

- **Date:** 2026-11-09 (the math-coding v4 migration)
- **Symptom:** a control that appended a state to the state list made the
  check exit `255` (Emacs died while reading the file), and the map said
  "the check did not run" rather than "the check bit".
- **Cause:** the method reads the exit code of a check under its control.
  `1` is a failure, `0` is a check that cannot see the subject, and
  everything else — including `255` — is a check that did not run.
- **Fix:** break the subject so that an assertion fails, not so that the
  file stops being readable. Removing a state from a list that ends with
  the closing parenthesis changes the count and breaks the syntax at the
  same time; swapping two states changes the contract and keeps the file
  readable.
- **Convention:** a check is a claim about behaviour. A control that
  destroys the file destroys the claim too.

### §11.6 — a hook on a variable that no longer exists is not a hook

- **Date:** 2026-11-09 (the parity analysis)
- **Symptom:** `lib/yeah-gptel.el` registers three gptel hooks. Two of
  them exist in current gptel; the third, `gptel-fsm-handlers`, does
  not. `add-hook` on an unbound variable succeeds, the install function
  reports success, and the hook is never called by anything.
- **Cause:** gptel changed its surface: the current hooks are
  `gptel-prompt-transform-functions`, `gptel-pre-tool-call-functions` and
  `gptel-post-tool-call-functions`, and gptel grew an internal state
  machine of its own. A hook that no longer exists cannot fail, and a
  registration that cannot fail is indistinguishable from a working one.
- **Fix:** a hook is a claim about a foreign program, and it needs a
  check like any other: the check must ask the foreign program whether
  the variable is bound, and its control must remove the binding and
  make the check red.
- **Convention:** when registering a hook in a program you do not own,
  assert that the variable exists, and record that assertion as a claim.

### §11.7 — `defun` with `&key` does not bind keyword arguments in this Emacs

- **Date:** 2026-11-12 (the run context of Stage 6)
- **Symptom:** a function defined with `(defun f (&key a b) …)` called as
  `(f :a 1 :b 2)` binds `a` to `1` and `b` to `:b`: the keywords are
  taken as positional arguments. The byte compiler also warns
  "`f' called with 4 arguments, but accepts only 3", and the call fails
  at runtime with "wrong number of arguments" as soon as more than half
  of the declared keywords are passed.
- **Cause:** in the Emacs 30.2 this project is built against, the
  interpreter and the byte compiler compute the arity of a `&key`
  function as if the keys were ordinary required arguments, so the
  keyword convention is never applied. The same lambda list written
  with `cl-defun` works: cl-lib binds the keywords itself.
- **Fix:** write a function with keyword arguments as `cl-defun`, as
  `lib/yeah-runtime.el` and `lib/yeah-gptel.el` already do.
- **Convention:** `cl-defun` replaces the docstring with a generated
  one, so the keyword arguments of a `cl-defun` are documented in the
  comment above it, not only in the docstring.

### §11.8 — `json-serialize` writes `nil` as `{}`, not as `null`

- **Date:** 2026-11-12 (the canonical projection of the placements)
- **Symptom:** a boolean field of the journal reads `{"ok":{}}` where a
  reader expects `true` or `false`, and a reader that tests the value
  with `(if (plist-get record :ok) …)` sees a failure as a success.
- **Cause:** `json-serialize` treats `nil` as an empty object, because
  `nil` is an empty alist. The symbol `:false` is the JSON false, and
  `:null` is the JSON null.
- **Fix:** write booleans as `t` and `:false`, and read them back as
  `(memq value '(nil :false))` when the value may come from either the
  in-memory result or the journal.
- **Convention:** the journal is a public artefact: what a client reads
  from it must be what the field means.

### §11.9 — `string-match-p` does not update the match data

- **Date:** 2026-11-12 (the agent presets)
- **Symptom:** a function that looks for a header with `string-match-p` and
  then reads `match-end 0` returns a position that belongs to an earlier
  match — or to nothing at all. The first call works and the second one
  does not, which looks like state in the wrong place.
- **Cause:** `string-match-p` returns the position of the match and leaves
  the match data as it was. `match-end 0` then answers about the previous
  match, not about the one that just happened.
- **Fix:** use `string-match` when the match data is needed, and prefer
  `string-prefix-p` when only the beginning of a string is in question.
- **Convention:** a position that a function computes must come from the
  call that computed it, never from the match data of another call.

### §11.10 — `plist-put` mutates the plist it is given

- **Date:** 2026-11-12 (the agent presets)
- **Symptom:** a function that builds a plist with `plist-put` returns the
  values of an earlier call: the name of the first preset is the name of
  every preset.
- **Cause:** `plist-put` changes the list it is given when the property is
  already in it. A literal list in the source is a constant shared by every
  call, so the first call writes into it and every later call reads it.
- **Fix:** build the empty plist with `list`, not with a literal, and
  assign one property at a time: a `setq` with several pairs does not
  promise that the next pair sees the previous one.
- **Convention:** a value that a function returns must be built by that
  call; a constant in the source is not a scratch pad.

### §11.11 — the model names the arguments of a tool; the registry expects positional

- **Date:** 2026-11-12 (the live coding task)
- **Symptom:** every tool call fails with "expected N..M args, got K".
- **Cause:** the model sends named arguments (`:path`, `:offset`, ...), and
  `yeah-tools-call` expects positional arguments in the order the tool
  declared them. The mismatch is invisible in offline tests because the
  fake transports pass positional arguments.
- **Fix:** normalize at the boundary — `yeah-tools-normalize-args` maps
  named arguments to the declared positional order, and a missing optional
  argument keeps its place as nil so that later arguments do not move.
- **Convention:** the tool contract is a contract about order; the model's
  contract is about names. The adapter owns the difference.

### §11.12 — JSON false arrives as `:json-false`

- **Date:** 2026-11-12 (the live coding task)
- **Symptom:** a model that passes a boolean argument is refused with
  "arg N (replace_all) expected boolean".
- **Cause:** gptel parses the model's JSON with `:false-object
  :json-false`, so JSON `false` arrives as the symbol `:json-false`, not
  as nil. The type check then rejects the argument.
- **Fix:** normalize JSON booleans and null at the boundary too —
  `:json-false` and `:json-null` mean nil, and `:json-true` means t.
- **Convention:** a tool that declares a boolean argument must accept
  every spelling of false that a provider can produce.

### §11.13 — an edit that is never saved is not an edit

- **Date:** 2026-11-12 (the live coding task)
- **Symptom:** the edit tool reports "Replaced 1 occurrence", and the file
  on disk is unchanged, so the model reads the broken file again and
  retries forever.
- **Cause:** the tool edited the buffer without saving it. An agent that
  cannot save cannot finish a coding task.
- **Fix:** the edit saves the buffer by default
  (`yeah-edit-save-after-edit`), with the undo boundary preserved so the
  person can revert. Saving also must not add a final newline to a file
  that had none, or the tool silently reformats the file.
- **Convention:** a coding agent's changes must reach the file; review is
  undo, not an unsaved buffer.

### §11.14 — the tick of a file is how the model proves it read it

- **Date:** 2026-11-12 (the live coding task)
- **Symptom:** the model's guarded edit is refused with "stale tick",
  because the model passed 0 as the tick.
- **Cause:** the model had no way to learn the tick. The read tool did not
  return it, so the model guessed.
- **Fix:** the read tool returns the tick in its metadata, and the edit
  tool's description says to pass the tick from the read result, or to
  omit it to skip the guard.
- **Convention:** optimistic concurrency is only useful when the reader
  can see the version it is supposed to compare against.

### §11.15 — the tick must be visible to the model, not only to the edit tool

- **Date:** 2026-11-12 (the live interactive path)
- **Symptom:** the model's guarded edit is refused with "stale tick",
  because the model passed 0.
- **Cause:** the read tool returned the tick in its metadata, but the
  model's view of the result (`yeah-result-model-text') did not include
  the metadata, so the model never saw the tick.
- **Fix:** the model's view of a result carries the tick as `[tick: N]`
  when the result has one.
- **Convention:** a value the model must pass to a guarded edit must be in
  the model's view, not only in the result's metadata.

### §11.16 — a session that cannot be resumed cannot be quit

- **Date:** 2026-11-12 (the live interactive path)
- **Symptom:** `M-x yeah' after a restart opens a new session, and the
  pending inputs of the old one are not found.
- **Cause:** the product created a new timestamped session id on every
  open; the restart had no way to resume the previous session.
- **Fix:** `yeah-product-open' accepts a session id to resume, and
  `yeah-product-latest-session-id' finds the most recent session of the
  project, so a person can quit and come back.
- **Convention:** a quit is not a delete.  A restart must find the
  previous session, or the pending work is lost.

### §11.17 — the tick is still in the metadata, so the model cannot guard

- **Date:** 2026-11-13 (the tool descriptions)
- **Symptom:** a guarded edit is refused as stale, because the model
  passes a tick it cannot know: the reader keeps the tick in the result
  metadata, and the model's view of the result does not carry it.
- **Cause:** `yeah-result-model-text' renders a tick that sits at the
  top level of the result (`(plist-get value :tick)'), but the reader
  tools put theirs in `:metadata'; no tool produces a top-level `:tick',
  so the `[tick: N]' line never appears.  A read of a file that no
  buffer visits has no tick at all.
- **Fix:** not fixed here.  The tool descriptions no longer promise the
  model a tick it cannot see, and the `edit' description says that the
  refusal reports the current tick, which is true.
- **Convention:** a value the model must pass to another tool belongs in
  the model's view of the result.  A renderer that supports a value no
  producer emits is not a fix (see §11.15, which claims this is done).

### §11.18 — a parenthesis without a backslash is a literal character, not a group

- **Date:** 2026-11-22 (the pictures of the site)
- **Symptom:** a rule that every check depends on never fires, and every
  check stays green: the pattern of the name of a file
  (`tests/support/yeah-diagram-files.el') was written
  `"[A-Za-z0-9._-][A-Za-z0-9._/-]*\\.[A-Za-z0-9]+(:[0-9]+)?"`, and it
  matched no name of a file at all.  The words `service', `socket' and
  `delegate' were therefore found inside the names of the files and not in
  the drawing, and a picture that said neither of them passed the check.
- **Cause:** in the regexp of Emacs a parenthesis without a backslash in
  front of it is a literal character and not a group; the group is written
  `\\(…\\)' (a shy group) and `\\(?:' is its capturing brother.  So
  `(:[0-9]+)?' asks for the text `(:127)' and not for a colon and a number.
  Measured in Emacs 30.2: `(a)' does not match `a', and `\\(?::[0-9]+\\)?'
  does.
- **Fix:** the group is a shy group now, and the rule that the name of a
  file is not a word of the picture lives in one place -- in
  `yeah-diagram--words', which every way of reading the words of a picture
  goes through.
- **Convention:** a pattern that is meant to group is written with a shy
  group, and a pattern that must match something is measured before it is
  trusted: `string-match-p' with the pattern and with the text says in one
  line whether the pattern matches at all.  A rule that cannot fire is
  invisible in the verdict of a check and costs more than a broken one,
  because it promises a measurement that is not there.

### §11.19 — `nth` walks the chain of a pair and needs a list in it

- **Date:** 2026-11-22 (the pictures of the site)
- **Symptom:** a check that read the body of a package of a picture died with
  the code 255 and no verdict at all: the pair that carries the name of the
  package and the text of its body was written as a dotted pair
  `(NAME . BODY)`, and the body is a string and not a list.
- **Cause:** `nth' walks the chain of the cdr and asks every cell of it for a
  list, so a dotted pair works only as long as the cell is a list.  Measured
  in Emacs 30.2: `(nth 1 '("a" . "b"))' raises
  `Wrong type argument: listp, "b"', and `(nth 1 '("a" "b"))' answers `b'.
- **Fix:** the pair is a list of two elements now -- `(NAME BODY)' -- which is
  the shape the reader of the pictures uses for its other pairs
  (`yeah-diagram--components', `yeah-diagram--broken-references').
- **Convention:** a pair that is read with `nth' is a list of two elements and
  not a dotted pair; `cons' with a dotted pair is for the cell of a list and
  not for a record that is read by index.

### §11.20 — an automated docstring fixer that swaps a verb mid-sentence
breaks the sentence, and a rewritten first line with a closing quote
closes the docstring early

- **Date:** 2026-12-03 (the checkdoc wave on the working tree)
- **Symptom:** a script that made the docstrings of `lib/' follow the
  conventions of checkdoc produced forty lines of broken grammar -- "the
  session of STATE run on", "the option that offer ANSWER", "pending
  questions for test" -- and several docstrings that ended before their
  text did, so the prose below the closing quote became code and six
  files stopped parsing ("End of file during parsing" in `yeah-life',
  `yeah-model', `yeah-risk').
- **Cause:** the fixer replaced a word of the first line with the
  imperative that checkdoc suggests.  checkdoc flags any third-person
  verb in the first line -- mid-sentence as well -- and the imperative of
  a verb in the middle of a sentence is broken grammar.  The same script
  ended some rewritten first lines with a closing quote where the
  original line had none: the docstring of these lines continued on the
  next lines, and the quote closed it at the end of the first line.
- **Fix:** the broken lines are repaired and the tree is clean (the
  checkdoc claim holds).  The convention, and the reason this entry is
  here: a word-level replacement never fixes a docstring line -- the
  line is rewritten whole, it ends where its sentence ends, and a line
  whose docstring continues carries no closing quote.  A fixer that
  cannot promise that is a generator of this trap.
- **Convention:** the first line of a docstring is written by a person,
  read whole, and ends with the period of its first sentence; every
  argument the function takes is named in it in upper case or none is;
  a script may find the lines that break the conventions, and a person
  writes the lines that fix them.

### §11.21 — a checker that dies in the middle answers green to a script
that only counts its output

- **Date:** 2026-12-03 (the checkdoc harness on the working tree)
- **Symptom:** a batch harness that ran checkdoc over every file of
  `lib/' answered "0 diagnostics" while half of the files of the same
  directory did not parse at all: the harness died on the first file
  whose read failed, its own abort was the only message on stderr, and
  the script that counted the diagnostics counted zero and reported
  green.  A per-file compile scan run without the load path stopped at
  the first unresolvable `require' of every file and never read the
  rest of any of them, so it answered clean while the real errors sat
  below the first `require'.
- **Cause:** the harness (and the scan) treated "the checker said
  nothing" as "the checker found nothing".  A checker that dies before
  it finishes produces no diagnostics, and zero diagnostics of a dead
  checker are not a pass.  The compile scan had a second hole: without
  the load path of the tree, batch-byte-compile stops at the first
  `require' it cannot resolve and never reaches the rest of the file.
- **Fix:** the harness wraps every file in a `condition-case' and
  reports "CHECKER FAILED" as its own diagnostic, so a dead checker is
  a visible failure and never a zero.  A scan that measures a tree
  runs with the load path of the tree, or its answer names the files it
  could not read.
- **Convention:** a script that counts the findings of a checker must
  distinguish "the checker found nothing" from "the checker did not
  finish"; the second is a failure of the checker, and it is reported
  as one.  A clean answer from a tool that was interrupted is a lie the
  next wave builds on.

### §11.22 — an Emacs time value is not a number, and a file name is not a
list

- **Date:** 2026-12-07 (the attached fallback of `M-x yeah')
- **Symptom:** a service that did not start fell back to the attached
  placement, and the fallback died with `wrong-type-argument
  number-or-marker-p' on a pair like `(1796466506701291292 . 1000000000)':
  the person got neither placement.
- **Cause:** `file-attribute-modification-time' returns an Emacs time
  value -- on this Emacs a cons of nanosecond ticks and the divisor -- and
  the sort of the sessions compared it with `=' and `>', predicates that
  take numbers.  The same comparator held a second defect under the first:
  its tie-break asked `car' of a file name, a string, so two journals that
  share a second would have died with `wrong-type-argument listp' had the
  first crash not hidden them.  And the same belief emptied the Updated
  column of the session list, whose renderer accepted only a number while
  the index supplies the time value.
- **Fix:** the sort compares the times with `time-equal-p' and
  `time-less-p', breaks a tie by the name of the file, and the list
  renders the time value it is given.
- **Convention:** a value of `file-attributes' and `current-time' is a
  time value, not a number: compare it with `time-less-p' and
  `time-equal-p', and render it with `format-time-string'.  `=' on it is a
  crash, and `numberp' on it is a silent loss; and `car' is for conses,
  never for the strings `directory-files' returns.

### §11.23 — a stale byte-code file wins over a fresh source

- **Date:** 2026-12-07 (the install of wave i19)
- **Symptom:** the machine kept serving the kernel of the day before the
  merge: the installed copy answered with a defect the merged source had
  already fixed, and the message the person saw named no cause.  Every
  load said `Source file ... newer than byte-compiled file; using older
  file' -- a line that reads like a note and was the failure itself.
- **Cause:** the install updated the sources with `git checkout -B' and
  left the `.elc' of the last install in place.  `load-prefer-newer' is
  nil by default, so Emacs loaded the older byte-compiled file, not the
  newer source.  The stale files also sat in the way of the next compile:
  `byte-compile-all' over them answered arity and free-variable warnings
  the same sources never produce in the checkout, and after they were
  removed the same command answered clean.
- **Fix:** the install removes the `.elc' of the last install before
  anything loads from the copy, compiles the fresh sources clean with
  `byte-compile-all', and only then regenerates the autoloads (the steps
  of the merge in AGENTS.md).
- **Convention:** an install that updates sources but not their
  byte-code updates nothing.  A warning that says "using older file" is
  not a note about freshness -- it is the report of which code will run,
  and it is read before the verdict, not after.

### §11.24 — `pgrep -f` matches the command line of the check itself

- **Date:** 2026-12-08 (the live session `session-2-8cbebf`, ход 2)
- **Symptom:** a liveness check of the method
  `pgrep -f 'mathc run' >/dev/null && echo RUNNING || echo DONE`
  answered RUNNING four times in a row after the run had already
  finished: the answer of the method was on disk since 01:13:09, and the
  check kept saying the process was alive at 01:20:45.  The log it
  counted was frozen at the same 2 756 lines in every poll.
- **Cause:** `pgrep -f` matches the full command line of every process,
  including the shell that runs the `pgrep` itself.  The pattern
  `mathc run` appears in the command line of the poll, so the poll
  always finds at least one match: itself.  A check whose subject is its
  own command line cannot fail, and a check that cannot fail is a
  comment.
- **Fix:** the pattern must not match the text of the check:
  `pgrep -f '[m]athc run'`, or wait on the recorded PID of the process
  instead of searching for its name.  The verdict of a run is read from
  the records of the method (`.math/v7/runs.jsonl`) or from the exit of
  the process, not from the survival of a name.
- **Convention:** before trusting a liveness check, ask what it matches
  when the subject is gone.  If the answer is "itself", the check is not
  a check.  Unknown is not pass, and RUNNING forever is unknown wearing
  the clothes of an answer.

### §11.25 — a log that stopped growing is not a process that is alive

- **Date:** 2026-12-08 (the same session)
- **Symptom:** the loop learned whether the method was still running by
  `sleep N; wc -l /tmp/mathc-run2.log` -- ten commands that slept
  (45, 90, 20, 100, 110 and five times 115 seconds; 940 seconds of
  sleeping in one turn), while the entry point of the repository says
  the opposite: "the run of the method is waited for, not watched ...
  no runner holds a command that sleeps".  The line count of the log was
  the only "vital sign", and it was a frozen one.
- **Cause:** watching an artifact instead of waiting for the process.
  A log is the trail a run leaves, not its state: a run can be quiet
  for minutes while it works (the same session's first three attempts
  were killed by the bash tool exactly for being quiet on the pipe), and
  a finished run leaves a log that never grows again.  Nothing about a
  frozen file says whether the process lives, and nothing about a
  growing one says that the process is the one the question is about.
- **Fix:** wait for the process you own -- its exit code, its PID, the
  records of the method -- and read the verdict from the place the
  method writes it.  The gate of this repository is the pattern: it
  waits for the run in the foreground and polls no log.
- **Convention:** no answer about a process comes from sleeping and
  looking at its trail.  A command that sleeps to learn is a runner that
  watches, and the rule of the repository names it as a defect before it
  names it as a habit.

  *Closed further on 2026-12-08 (wave i25): the telling is checked.*  The
  trap bit the fixed-point session itself -- the first live run of wave
  i24 gave `mathc run' an idle bound of 120 seconds and lost the method
  in its quietest check.  Since the wave, the prompts of both paths and
  the description of `bash' name the quiet stretch and the idle bound,
  and the claim `the-model-is-told-a-quiet-command-may-be-working' holds
  the telling with a control that takes it away.

  *And the same class bit the claim of the telling itself (wave i27):
  the first control of
  `the-model-is-told-a-quiet-command-may-be-working' replaced one
  sentence while the word quiet appeared twice in the prelude, so the
  telling survived the mutation and the run answered inconclusive.*  A
  control whose pattern matches nothing reaches nothing, and the run of
  the method answers it as inconclusive -- never pass.  Since wave i28
  the standing check
  `tests/checks/check-every-control-reaches-its-subject.sh' applies
  every control of every active claim to a copy of the files it names
  and requires a change, so a control that reaches nothing is caught
  while the wave is being written and not at the gate.

### §11.26 — a detached process carries its answer away from the run

- **Date:** 2026-12-08 (the same session)
- **Symptom:** the run of the method was started with
  `setsid nohup mathc run > /tmp/mathc-run2.log 2>&1 < /dev/null & disown`
  -- and it succeeded: 47 of 47 claims, verdict green, 262 seconds of
  wall time.  The turn that started it never learned any of that: the
  process was detached, the answer had no path back into the context of
  the model, and the turn kept polling until the person interrupted it,
  eight minutes after the answer had arrived.
- **Cause:** the escape from the timeout of the bash tool cut the only
  channel that could return the verdict.  A process detached from its
  turn answers nobody: the model cannot wait for it, the harness cannot
  stop it with the turn, and the host holds an orphan that outlives the
  work that needed it.  The kernel gap made the escape tempting -- the
  bash tool stops a command that is quiet on its pipe, and nothing waits
  for the end of a job -- but the escape itself was the model's, and it
  turned a green run into eight minutes of blindness.
- **Fix:** keep the answer inside the turn: the run is waited for, its
  exit and its verdict are delivered to the model that asked for them,
  and a process that must outlive its turn is stopped by the owner of
  the turn before the turn ends.  The repair of the kernel gap (a way to
  start a long check and wait for its verdict) is the open work this
  trap names.
- **Convention:** detaching a process to dodge a limit does not buy
  time -- it sells the answer.  A run whose result cannot reach the run
  that started it was never started for that run.

### §11.27 — a synchronous tool computation freezes the interactive placement

- **Date:** 2026-12-10 (the live report of Igor Bykov, before the waves
  of that day)
- **Symptom:** an interactive session (`M-x yeah`) that analyzed work
  log files froze Emacs completely after about four minutes: neither the
  keyboard nor the mouse answered.  A restart resumed the session, and
  the person interrupted the run fifty minutes later because nothing
  visibly happened.
- **Cause:** the transport is asynchronous -- the model thinks over a
  curl process, and the interface stays alive, which is why the person
  compared Yeah with gptel-agent and found the difference only in the
  freeze.  The tool layer is not asynchronous: the read tool inserted
  the whole file into memory and counted all of its lines, and the grep
  tool inserted every file of a directory, each one whole, in the one
  thread the interface has.  A work log of hundreds of megabytes is
  minutes of frozen interface; a directory of thousands of logs is
  tens of them.
- **Fix:** bound the computation before it starts.  The read of a file
  past `yeah-files-read-max-bytes' inserts a window of its first bytes
  (wave i55); the grep of a directory scans a bounded number of files
  and bytes and says where it stopped (wave i56).  A bound that says
  what it cut is honest; a freeze is not.
- **Convention:** in an interactive placement every tool is a guest of
  the one thread the person owns.  A tool that can take minutes must
  either bound itself to seconds or run outside the thread -- and the
  bound must be visible to the model, not silent.

### §11.28 — a tool that answers in bytes the journal cannot write

- **Date:** 2026-12-10 (the live session `session-2-4ac805`, turn 3)
- **Symptom:** a run that read a screenshot (`read` on a 971 139-byte
  JPEG) died as `failed` with «the harness could not record the results
  of the tools: Wrong type argument: json-value-p» followed by the bytes
  of the file.  The journal kept a stand-in (`unserializable`) for the
  tool result, and the run never recovered: three planned tasks were
  already lost to a sibling defect, and the whole turn ended on a file
  no text tool should have opened.
- **Cause:** `read` does not distinguish text from bytes: it inserted
  the JPEG with `utf-8-unix` and returned the buffer as a string.  The
  journal sanitizes what it can and writes a stand-in for what it
  cannot; the ACP wire has no such layer — `yeah-acp--send-update`
  calls `json-serialize` directly, the raw bytes signal
  `json-value-p`, and the `condition-case` of the turn ends the run.
- **Fix:** refuse at the door.  `grep` already skips a buffer that
  holds a NUL in its first `yeah-files--binary-sniff-length`
  characters; `read` must do the same before it answers, with a
  structured refusal that names the file and says the tool reads text.
- **Convention:** a tool whose answer travels through JSON is a text
  tool.  Bytes that are not text are not an answer; they are a refusal
  the tool owes the model before the journal ever sees them.

### §11.29 — the exit code of a command is not the exit code of its pipe

- **Date:** 2026-12-11 (the review of `session-2-e8ed40`; the operator
  of the review and the model of the session both fell for it)
- **Symptom:** `./scripts/service-stop 2>&1 | tail -2; echo "exit=$?"`
  printed `exit=0` while the stop had refused with exit 3 — a live turn
  kept the service alive, and the reader of the pipe believed the
  restart had happened. The model of the session made the same move
  five times in one turn (`./scripts/dev map 2>&1 | tail`, `| head`,
  `| grep`, `| sed`) and never saw one exit code of the map.
- **Cause:** the exit status of a pipeline is the status of its last
  command; `tail` always succeeds. A refusal that speaks its code and
  not its text becomes invisible.
- **Fix:** when the code is the question, run the command alone, or
  under `set -o pipefail`, and read `$?` of the command itself. A
  refusal whose only carrier is the exit code must never travel
  through a pipe.
- **Convention:** text may ride a pipe; a verdict may not. A command
  whose 0/1/2/3 the reader will act on runs without a pipe, or the
  pipe carries the failure forward (`pipefail`) — and the log of the
  check names which one it was.

### §11.30 — a signal hook that signals (or re-enters) takes Emacs down

- **Date:** 2026-12-11 (the probes of wave i92, measured on Emacs
  30.2 of this host)
- **Symptom:** two probes, two deaths.  A `signal-hook-function' that
  raised an error of its own answered the caller with a segfault
  (exit 139, core dumped).  And a recorder whose *caught* error --
  swallowed cleanly by its own `condition-case` -- was raised while
  the recorder was already inside a signal: signal called the hook,
  the hook's journal write signaled, signal called the hook again,
  and the recursion of the C stack ended the process before any
  Elisp handler unwound.  A guard that catches the error does not
  stop the recursion that delivers it.
- **Cause:** `signal-hook-function` runs inside the C machinery of
  `signal`, before any handler is searched.  An error raised there is
  not an ordinary error; and even an error that will be caught at the
  Elisp level first re-enters the whole signal path, one C frame per
  recursion, until the stack dies.
- **Fix:** the flight recorder wraps its whole body in a
  `condition-case` that catches `error` and `quit` alike, and it
  refuses to re-enter itself: a dynamic `yeah-debug--recording` flag
  set for the extent of one capture makes the hook answer nil to any
  signal the recorder itself raises.  The fatal-sentinel check of the
  wave measures the child Emacs dying with the error's own exit code
  (255) while the trace is already on the disk — observation, never
  interference.
- **Convention:** a hook that lives inside `signal` owns three duties
  or it owns none: never signal, never re-enter, never swallow.
  And a test that reads `signal-hook-function` reads it outside
  `should`: the ERT of Emacs 29 binds its own signal hook around every
  `should` form, and a reading inside the form reads the hook of ERT.

### §11.31 — a scripted rewrite of a hand-formatted JSON rewrites the file

- **Date:** 2026-12-13 (wave i107, twice in one afternoon)
- **Symptom:** `json.dump` over `spec.json` produced a 990-line diff
  where 29 lines were the change: the dump rewrote the compact inline
  arrays of the whole file into one-element-per-line form.
- **Cause:** the file is hand-formatted; `json.dump` prints its own
  canonical layout and knows nothing of the file's conventions.
- **Fix:** never rewrite the specification whole.  Read it for
  validation with `json.loads`, edit it as text at the insertion
  point, keep the surrounding formatting, then `json.loads` the
  result again.  The diff of a registration is the registration.
- **Convention:** the diff is part of the review: a change of 29
  lines that shows 990 is a rewrite, not a registration.

### §11.32 — a scripted edit can put bytes into source no reader survives

- **Date:** 2026-12-13 (wave i107)
- **Symptom:** a Python replacement wrote a literal `\u0000` escape
  and then a stray double quote into a docstring of `lib/yeah-turn.el`;
  the file stopped reading ("Invalid read syntax", "End of file
  during parsing") and every require of it failed.
- **Cause:** the edit ran before any reader saw the file; the escape
  and the stray quote travelled straight into the source.
- **Fix:** after every scripted edit of an .el file, the file is read
  by Emacs before anything else runs: `emacs --batch -Q -L lib -l
  <file>` costs a second and answers the read syntax at once.  A
  mechanical paren-depth counter (strings and comments skipped) finds
  the missing closers the eye forgives.
- **Convention:** a scripted edit is not finished when the bytes are
  written; it is finished when Emacs reads the file.

### §11.33 — a control's restore wipes the work it was not committed for

- **Date:** 2026-12-13 (wave i108)
- **Symptom:** a control was applied to prove it bites, and the
  restore (`git checkout -- lib/yeah-acp.el`) erased the uncommitted
  B1–B3 of the same file -- twenty minutes of work, redone.
- **Cause:** the checkout restores to HEAD, and the work had never
  been committed; the control's restore cannot know the difference
  between "the control" and "the work".
- **Fix:** commit before any control.  The commit is the savepoint the
  restore returns to; the control's red output is recorded first, the
  restore second, the green re-run third.
- **Convention:** uncommitted code and controls never meet: the
  commit is cheap, the redo is not.

### §11.34 — a control that names its subject too broadly "fixes" the check

- **Date:** 2026-12-13 (wave i107)
- **Symptom:** the control of the batch predicate replaced
  `yeah-turn--batch-carries-finish-p` with `yeah-turn--finish-alone-p`
  everywhere -- including the definition it renamed -- so the renamed
  definition carried the batch logic under the old name, the check
  stayed green, and the control did not bite.
- **Cause:** the pattern matched the definition and the call site;
  the definition carried the very logic the control meant to remove.
- **Fix:** a control names one subject narrowly: the call site in the
  guard (`s/(yeah-turn--batch-carries-finish-p new)/nil/`), not the
  symbol.  And the bite is proven by running the check under the
  control before trusting it -- a control that never failed the check
  is a comment in sed form.
- **Convention:** the control edits the use, not the definition; the
  proof of the bite is a run, not a reading.

### §11.35 — the shape of a batch is rest args, and sed's `\n` is a newline

- **Date:** 2026-12-13 (wave i107)
- **Symptom (a):** a fake transport sent a batch as
  `(list 'tool-call (list spec1 spec2))` -- one flat call whose tail
  was garbage -- and the run dispatched only the first tool, then
  waited forever.  The event is `(tool-call spec1 spec2 ...)`: the
  batch is the rest after the tag, one call spec
  `((:name ...) args continuation)` per element.
- **Symptom (b):** a control written as `sed 's/\\n%s\\n//'` matched
  nothing: in a sed pattern `\n` is a newline, not the two characters
  backslash-n that the Elisp source carries.
- **Fix:** read the dispatch site before writing the fake
  (`(cdr answer)` at `yeah-turn--take-calls` is the truth); in sed,
  match a literal backslash with `\\\\` -- or pick a pattern without
  escapes at all.
- **Convention:** the fake transport is a contract test; the contract
  is read out of the dispatcher, never guessed from a single-call
  example.

### §11.36 — `call-process` in a `let` binding list runs before
`default-directory` binds

- **Date:** 2026-12-17 (wave i134)
- **Symptom:** the rewrite of the control-reach check into Elisp put
  `(call-process "sh" ...)` in the binding list of the same `let` that
  bound `default-directory` to the copy of the tree.  Every control
  ran in the directory of the Emacs that had loaded the check, edited
  the living tree instead of the copy, and the guard of the copy
  answered "reaches nothing" -- while the repository held the sed
  marks of forty-five controls that had never been asked to run
  there.
- **Cause:** the initforms of a plain `let` are evaluated before any
  variable is bound; only `let*` binds each variable before the next
  initform is evaluated.  A binding in the same `let` is not visible
  to the call that sits beside it in the binding list.
- **Fix:** `let*` when a later initform reads an earlier binding, and
  the comment that names the trap now sits at the call site of
  `check-every-control-reaches-its-subject.el`.
- **Convention:** a call that depends on a binding lives in the body
  of the binding form, or in a `let*` -- never in the binding list of
  a plain `let` beside the variable it reads.

### §11.37 — a connection the server accepts carries no buffer

- **Date:** 2026-12-17 (wave i137)
- **Symptom:** the fake ACP server of the agent-task check spoke its
  first line and the check died in the filter with `wrong-type-argument
  stringp nil`: `(process-buffer proc)` answered nil for the process
  the filter ran on.
- **Cause:** `make-network-process` with `:server t` creates a new
  process for every accepted connection, and that connection inherits
  the server's filter but not its buffer -- `(process-buffer conn)` is
  nil, and a filter that accumulates its wire in the process buffer
  dereferences nothing.
- **Fix:** the filter owns its accumulation buffer by name
  (`(get-buffer-create " *agent-task-fake*")`), not by the process: a
  check with one connection at a time needs exactly one buffer, and the
  buffer answers even when the process does not.
- **Convention:** a filter of a server never reads
  `(process-buffer proc)` -- the wire of the connection is kept in a
  buffer the filter itself owns.

### §11.38 — `case-fold-search` folds the classes of a regexp

- **Date:** 2026-12-17 (wave i138)
- **Symptom:** the seam repair of the delivered answer broke every
  dotted name it was written to protect: `spec.json' became
  `spec. json', because the class `[A-Z]' matched the lowercase `j'
  behind the dot.
- **Cause:** `case-fold-search' is t by default, and a character class
  that names uppercase letters matches their lowercase twins through
  the fold -- the class says one thing, the fold answers another.
- **Fix:** `(let ((case-fold-search nil)) ...)` around the replacement:
  the classes name their cases exactly, the sentence seam
  `sentences.Запрос' still opens, and the dotted names of the project
  keep their dots.
- **Convention:** a regexp whose classes distinguish case binds
  `case-fold-search' to nil around its use -- the fold is a global
  default, and a class that relies on it silently matches more than it
  says.

### §11.39 — a nested-quantifier regex over a whole file is an unbounded run

- **Date:** 2026-12-29 (the control-proof of the scroll-hints hot path)
- **Symptom:** an ad-hoc python patch script burned 97 % of one core for
  ~58 minutes beside the v0.71 Android build.  Its search was
  `re.search(r"\(defun …\b.*?\n(?:  .*\n)+?    \(setq …", source, re.S)`;
  the anchor did not match (the body was indented six spaces, the pattern
  assumed four), and the nested quantifier `(?:  .*\n)+?` under `re.S`
  backtracked over every partition of the file before giving up.
- **Cause:** a quantifier inside a quantifier, over a whole buffer, with
  `.` matching newlines, is exponential in the worst case, and a
  non-matching anchor is exactly the worst case: the engine tries every
  split of every line.  The one-liner looked like a string edit and ran
  like an unbounded computation; nothing bounded it, and the turn that
  started it was aborted, so the child survived as init's orphan
  (§11.26) and kept burning the core.
- **Fix:** patch code by exact string anchors -- `assert old in source`
  then `source.replace(old, new)` -- or by whole-line operations.  The
  controls of `spec.json` are exact `sed`/string edits for this reason;
  a control that needs a regex needs a linear, anchored one, without a
  quantifier nested in a quantifier.  An ad-hoc script that could loop
  carries a `timeout` bound: the rule of §11.27 for the interactive
  thread is the same rule for the shell.
- **Convention:** a regex is a computation, and a computation over a
  whole file must be linear or bounded.  `.*` nested in `+`/`*` under
  `re.S` is neither.  Find the lines by an exact anchor, rewrite the
  lines found, and never let the engine search for the anchor by
  backtracking through the file.

### §11.40 — a fixture's small budget dies under the delivery reserve

- **Date:** 2027-01-01 (wave i338, the first draft of the kernel-handoff
  fixtures)
- **Symptom:** a fixture bound the budget of the output tokens to 100
  and the very first tool batch was refused with «the budget of the
  output tokens was spent» before any call ran; the settle tail that
  writes the checkpoints never executed, and the road under test was
  never reached.
- **Cause:** the delivery reserve keeps a floor of 4096 tokens
  (`yeah-turn-output-delivery-reserve-floor`) whatever the share of the
  budget names.  The work line is the budget minus the reserve: a
  budget of 100 carries a work line of −3996, and `(>= output
  work-line)` is true at output zero.  A small budget is spent before
  the first call unless the fixture also binds
  `yeah-turn-output-delivery-reserve-fraction` and
  `yeah-turn-output-delivery-reserve-floor` to zero -- as the i323
  fixtures do -- or scales the budget to the production geometry.
- **Fix:** when a fixture names a small output budget, it names the
  reserve with it: fraction 0 and floor 0 for the old road, or a
  budget of the production scale (32768 and up) with the reserve left
  at its defaults.  A budget that dies under its own reserve floor
  tests nothing.
- **Convention:** the reserve is a property of the budget, not of the
  test; a fixture that moves one moves the other or names why not.

### §11.41 — a kernel-authored batch is a call list, and its ticks walk the machine

- **Date:** 2027-01-01 (wave i338, the kernel settlement at the spent
  budget)
- **Symptom:** the kernel built the handoff batch as
  `(list 'tool-call (list :name "handoff" args nil) nil)` -- the shape
  of a wire *answer* -- and the settlement signalled
  «cannot read the name of a tool» at `nth 0`; with the shape fixed,
  the settlement ticked `tool-end` straight from `post-decide` and the
  state machine answered «no transition from post-decide on tool-end».
  Neither defect executed once before the fixtures reached the road.
- **Cause:** a batch is a list of calls, and a call is
  `(TOOL ARGS CONT)`: `nth 0` is the tool spec, `nth 1` the arguments,
  `nth 2` the continuation.  The `tool-call` symbol opens an *answer*,
  not a call.  And the machine of the run owns the ticks: from
  `post-decide` a handoff must go through `tool-call` first
  (post-decide → awaiting-tool), then `tool-end` → `budget-ok` →
  `handoff` (awaiting-tool → accumulating → post-decide → handed-off).
- **Fix:** the kernel authors its batch with
  `(list (list (list :name "handoff") args nil))`, ticks `tool-call`
  before it journals the calls it does not run, and lets
  `yeah-turn--settle-handoff` walk the rest -- the same road every
  handoff takes.
- **Convention:** kernel-authored wire shapes are tested by a fixture
  that reaches them; a road that no fixture reaches is a comment that
  compiles.
