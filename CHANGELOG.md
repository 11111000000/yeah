# Changelog

All notable changes to Yeah are documented here, one section per
release, newest first.  Dates are ISO, in UTC.  One bullet per
user-visible change.

## v0.25.0 — 2027-01-02

Waves i327–i355: the answers that land, and the journal that reads
like the chat it is.

- the turn keeps its answer: an explicit `finish.answer` survives
  mid-road words after the last real tool call (i353), a provider cut
  names its stop reason — `length` means the refused calls, `stop` and
  `tool_calls` mean the run is safe, a missing word falls back to the
  usage reading (i354) — and the calls of a cut response are not
  executed: the bound of one response (i335)
- `edit` takes a list of pairs and applies the batch atomically —
  everything or a refusal, with one diff for the whole batch and the
  retry version covering it all (i350); `grep` answers with its
  matched context (`:context` 0–20), so seeing the line in place no
  longer needs a follow-up read (i347); a piped command answers the
  failing code instead of the pipe's (i351)
- the handoff holds the run together: the kernel settles the handoff
  at the spent budget (i338), the settlement names only the files
  still missing (i341), the default output budget rides the measured
  ladder to 131072 (i337), and a stale edit gets one safe retry
  instead of dying mid-answer (i328)
- the journal reads like the chat it is: activity call groups collapse
  by default with nested folds kept inside (i349), a permission grant
  sits beside its call (i355, reworking i310), the follow watermark
  yields to the finger (i348), and the copy-key walker reads both
  transient shapes of the kill ring (i330)
- sessions open fast and tolerate what they find: the list lives on
  the cheap index (i339, i352), a torn session file no longer breaks
  the list or errors on open (i336), the sidebar becomes a page on a
  narrow frame (i332), and the compact layout keeps one sheet (i329)
- the unattended roads name themselves: the live-task launcher forks
  its own session and names its child instead of dying silently (i331);
  the wave allocator counts origin/main, the worktrees and the
  changelog, so parallel waves stop colliding (i334); the claim budget
  rises to 150 and the recent waves sit in the standing spec (i343,
  i344)
- the site speaks from the tree: the numbers are recomputed out of the
  tree at every build (i340, i345), and the remark-study count is
  corrected — terminality counted without the finish call (i342)

## v0.24.0 — 2026-12-31

Waves i313–i326: the road that holds, and the tools that answer with
what the next call needs.

- a hand-rolled unattended driver no longer strands the work: the tree
  driver of `scripts/live-task-launch` holds until the chain of
  micro-runs settles instead of walking away after the first turn —
  33 of 33 continuations died with their process before (i325)
- the output-budget checkpoint fires at 65 percent and writes the
  handoff state proactively, so a run that is about to cross its budget
  hands the next ask a file instead of a refusal mid-sentence (i323)
- `journal-query` gains the timeline mode (one line per record), the
  compact default with the real length stated, and the anchor cursor
  that pages around a record id — the agent no longer burns 36 shell
  calls reading its own journal (i322)
- the `grep` tool names the files it skipped past the size bound with
  their count and the bound, instead of a bare "No matches" over a
  silence — the needle was in the skipped 2.8 MB journal (i321)
- the tools return what the next call needs: `write` answers with the
  `:version` it wrote, and `journal-query` refuses a present-but-empty
  `:type` by name instead of answering "0 records of type :" (i320)
- one definition of the answer for the run: a run that already
  delivered words promotes a finish summary longer than the longest of
  them, so the person reads the 261-character summary instead of the
  82-character road remarks (i319)
- the journal buffer follows the end it shows, the pulse rides the last
  row, one heading wears one mark, and the entry is the buffer's text —
  the live tail no longer fights the reader (i318)
- the turn reads the arguments the transport sends: plist, positional
  list or string normalize once at the entry of the batch, and a
  malformed call names its shape instead of failing downstream (i317)
- the Yeah provider of Paseo stopped timing out on the phone: the
  service start no longer builds the data home under a read-only store,
  and the wire names its failures instead of masking them as a parse
  error with no id (i316)
- the entry point AGENTS.md says each rule once and carries the two
  non-negotiable rules inside the 8192 characters the kernel reads into
  its prompt (i315)
- the reliability road lands its eight findings: the handoff
  normalizer, the task lease, the drain with grace, the budget
  checkpoint, the literal grep with parent preflight, the quota circuit,
  the finish answer discipline, and the reliability gate (i314)

## v0.23.0 — 2026-12-30

Waves i311–i312: the kernel reads stop obeying foreign file name
handlers, and the prompts shed their text properties.

- a foreign package's file-name handler no longer runs inside the
  kernel's own read path: the read tool, grep and
  `yeah-untrusted-open-file` bind `inhibit-file-name-handlers` around
  every `insert-file-contents`, so a read the model asks for never
  launches the person's external viewer — openwith had put its handler
  into `file-name-handler-alist` and the read tool opened the file in
  it (i311); the service child strips an openwith entry at start as
  well
- prompts shed their text properties at three independently checked
  layers: the composer returns `buffer-substring-no-properties` and
  sets `yank-excluded-properties` to t, the queue boundary strips every
  string of an entry — prompt and frozen alike — before id hashing, and
  the serializer walks the queue before `prin1-to-string`; an
  org-formatted prompt that carried syntax-table char-tables no longer
  inflates a 432-byte message past the 262144-byte queue limit (i312)

## v0.22.0 — 2026-12-29

Waves i305–i309: xwidgets in the default Emacs, the public extension
contract, the service child of the phone, keyless accounts with failure
classes, and the Android sockets under files.

- the default Emacs of the development shell carries xwidgets: Emacs 31.1 gtk3 from a pinned nixpkgs input, while the other shell tools and the explicit `emacs30` command stay on the stable release; the obsolete macros are migrated, a real WebKit page changes its title under Xvfb, and the kernel byte-compiles clean on 29.4, 31.1 and 32.0.50 (i305)
- the public extension contract v1 is explicit, checked and small: a package activates through the service init file, checks the exact contract version, registers through the existing tool registry and declares its kind and risk; the example under `examples/extension-v1/` registers, runs and leaves the registry clean after uninstall (i306)
- the service child of the phone rides the child program: `yeah-service--emacs-program` prefers `yeah-child-program` -- the launcher the port ships, which `yeah-eval-child` already uses -- over `/proc/self/exe`, so the service placement starts on Android instead of dying before it binds its socket (i307)
- local accounts need no secret and provider failures have a structured class: an account spec gains an explicit `:auth :none` for a local or self-hosted endpoint while the keyed skip stays the default, and the gptel adapter classifies a provider failure into quota-exhausted, rate-limited, auth-failed, transport-failed or provider-refused; the turn retries, falls back or stops by that class and journals it with the fallback or error (i308)
- the Android sockets live under the app's files directory -- `HOME/.local/share/yeah/run` -- never under TMPDIR, the cache Android may clear between launches, so the next owner finds the socket of a dead owner and sweeps it while the child is not left serving a socket nobody names (i309)

## v0.21.0 — 2026-12-29

Waves i286–i304: the person's language, the journal that keeps up, and the
agent in a separate process.

- the interface and the agent speak the person's language: English by default, Russian when the setting says so; every kernel surface — approval, composer, session list, sidebar, doctor, mode line, product, debrief — goes through one catalog, and the audit names missing, dead and broken entries (i298–i300)
- the journal keeps up with the run: the refresh timer no longer dies after a stall the fork diagnosed (the schema accepts the `:gc_s :awake_s :sleep_s` breakdown), and a record appended to a session pushes a refresh instead of waiting for the half-second poll (i302); a replaced block keeps the tail follow, and an unselected window follows its own tail (i290)
- the service placement opens without prompting: `yeah-service-open` starts a clean service Emacs, answers a prompt and reloads a session through `session/load`, so the mobile product can run the agent in a separate process and keep the UI on its own thread (i304)
- the usage record attests the model that actually served the request (i295); the output budget never refuses the exit (i296); the demand and the verdict honour a delivered answer (i297)
- the kernel stamp names the Emacs it runs on (i286); the loaded skill body travels framed as instructions (i288); journal-query measures a turn and its tool counts (i292); a fresh worktree inherits the method evidence (i291); the guidance-artifacts tests stand and every control bites (i301, i303); the self-rule names the unknown and bars self-contamination (i287, i294); the delegation canary speaks the delivery contract (i293)

## v0.20.0 — 2026-12-29

Waves i267–i285: the responsive journal, the debug ladder, and the
Qwen road.

- the journal tick renders only what moved and the UI scrolls by pixels (i282); the decoration reaches every line of the journal, and the phone is trusted by its font (i277)
- an auto allow settles the request it answers: the run reads running, not a question forever owed, and the chat hides the grant nobody was asked about — the phone walk no longer counts twenty waiting approvals that were never questions (i283)
- the provider carries a fourth account: Qwen Token Plan beside the three GLM accounts of Z.ai; the default account stays `zai_3`, and an account without a key is not published (i273, the owner's decision of 2026-12-29)
- the icons revive: the gate asks `char-displayable-p` with a character (i281), the registry answers for every state the UI names and yields icons on Android when the bundled font is ready (i274), and the header verbs read as one thing everywhere (i276)
- the stylus tap that slides answers on its release (i272), and the guarded drag reads a stale release position as a gone drag, never as a signal (i275)
- the journal mode line names its refusal as words, never as an empty line (i270), and the bounds of a request measure the time the main thread ran — a freeze gives the request its bound back instead of a timeout (i271)
- the system stand composes every surface on demand and prices every leg (i278), reaches the phone clothes (i280), and the postmortem bundles the evidence of a session — a journal-less session is blocked (i279)
- the walk of the screens walks its service again: ten cases that never ran, and a cancel nobody confirmed (i268); the supersede control breaks the function the test drives (i267); lib passes checkdoc whole and the document names the toggles as they are (i269)
- the service-UI test waits for the consequence within a bound, not one fixed slice of time — the wait is the while's body, so a late render is waited for up to the deadline, and the full suite no longer reddens when a neighbour's process output steals the debounce window (i284, i285)

## v0.19.0 — 2026-12-26

Waves i251–i266: the short front page, and the refusal that names the
truth.

- the site is ten buffers: the front page is a short seven-window pitch (4.7× fewer words), the details live on the how-it-works, why-emacs, install, reference and evidence pages, the mobile build is offered on the front page, and two new diagrams — the machine with an oracle and the meeting of the two epochs — are drawn (i259)
- every picture of the site reads at its size (i251); the pictures of the front page open in one zoomable gallery, and the benchmark page compares the whole sessions of two harnesses side by side
- the page of the benchmark compares a solo Yeah run with the competitor's latest (i253)
- the end of a run settles the questions it leaves behind, and the approval pulse lives while a question waits (i252)
- the stylus slide answers the pressed thing, and the composer's Send answers the pen (i254)
- journal frames carry thin one-pixel window dividers (i255), and the decoration font installs itself into the person's fonts (i256)
- one launcher of the child Emacsen: every road that starts a child takes the program and the environment from one place, and a job answers its bare number (i258)
- a refused model change names the truth: `session/set_config_option` publishes the model the session really runs on before it refuses an unknown model or option — the selector of the person returns to the truth (i265)
- the handoff survives the spent budget: the path scan anchors its match, and the settlement follows the line (i264)
- the walk names the icons installer, and the tree carries the changelog again (i257)

## v0.18.0 — 2026-12-25

Waves i213–i250: the permissions of the person and the type of the
phone.

- the permissions of the person are visible: the approval question asks one line and unfolds the paperwork behind d (i230, i232), the ledger of the standing grants shows what the person gave and takes it back by one tap (i231), and the key of a grant is the name of the thing the action acts on -- the repair the phone needed (i241)
- two roads of evaluation: the living Emacs behind one explicit, revocable grant (i233) and the child Emacs that is always there (i234); the print cuts while it prints, the last value is the answer, the job ledger forgets
- the type of Yeah is Fira: every surface reads in Fira Code and Fira Sans and the site ships the same pair (i236-i239); the prose of a message reads as prose (i236)
- the mode line is composed like a NANO line (i242) and carries the icon of its kind (i246)
- the walk of the screens: every interactive command of the kernel opens its surface or refuses by user-error, and the walk names every interactive command of lib/ (i243); three screens it caught are repaired
- the hygiene of the release audit: the docstrings of lib pass checkdoc again and a control is a command without a prose tail (i244); the composer repair exists once (i239); the station checks its temporary directory before its children run (i240)
- the phone road: the approval raise road absorbed into the kernel (i220), the tap walks the road of RET (i221), the attached approval survives a loaded gate (i215), the type steps down in a small frame (i235), the mobile page carries the builds to v0.61
