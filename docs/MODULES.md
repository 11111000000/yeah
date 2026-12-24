# MODULES — the map of lib/

One line per module, in families.  A family is navigation, not a rule:
modules of one family often require each other; the require graph stays
acyclic (ELISP_BEST_PRACTICES §1.3).  When two names could be confused,
the family says what the difference is.  This file is held honest by
`check-the-module-map-covers-lib': every file of `lib/' is named
here, and every name here is a file of `lib/'.

## The turn and the run

- `yeah-loop.el` — the FSM transitions of the agent loop
- `yeah-turn.el` — one turn of the model
- `yeah-state.el` — the agent FSM states
- `yeah-state-diagram.el` — the diagram of the state machine from the code
- `yeah-run.el` — the context of one run
- `yeah-run-context.el` — the facts of the run that is working now
- `yeah-run-status.el` — what the run of the model has cost so far
- `yeah-scheduler.el` — one batch of tool calls
- `yeah-answer.el` — what counts as an answer of a model
- `yeah-model.el` — the models a session may run on
- `yeah-gptel.el` — private gptel transport adapter

## Sessions and journals

- `yeah-session.el` — append-only JSONL session log
- `yeah-sessions.el` — the sessions of a project
- `yeah-session-list.el` — browse Yeah sessions
- `yeah-session-mcp.el` — the MCP servers of a session
- `yeah-journal.el` — the shared Yeah session journal
- `yeah-journal-query.el` — the journal answers questions by the fields of its schema
- `yeah-json-query.el` — any JSON file of the project answers questions by its fields
- `yeah-events.el` — the vocabulary of the session log
- `yeah-debug.el` — the flight recorder of signaled errors
- `yeah-debrief.el` — the debrief: one report of what just happened
- `yeah-disciplines.el` — the four discipline blocks both prompt roads tell
- `yeah-org.el` — the session as an Org file
- `yeah-compact.el` — compaction over the session journal
- `yeah-context.el` — context budgets and projections
- `yeah-ui.el` — a pure projection of the session journal

## Tools and effects

- `yeah-tools.el` — the in-process tool registry
- `yeah-result.el` — structured tool results and output artifacts
- `yeah-builtins.el` — built-in tool specifications
- `yeah-files.el` — bounded file discovery and reading tools
- `yeah-edit.el` — guarded editing tools
- `yeah-version.el` — a version token for a file on disk
- `yeah-diff.el` — preview Yeah tool changes without applying them
- `yeah-verify.el` — what an effect verified, and what it did not
- `yeah-git.el` — git tools for reviewing and committing a change
- `yeah-refactor.el` — the refactoring tools, named by their intent
- `yeah-process.el` — asynchronous shell processes and jobs
- `yeah-fetch.el` — the bounded fetch of one http or https URL
- `yeah-proc.el` — the state and the ticks of a process, read without a race
- `yeah-runtime.el` — asynchronous runtime guards
- `yeah-life.el` — the life of a child process
- `yeah-shell.el` — the *yeah-shell* REPL buffer
- `yeah-shell-guard.el` — the guard of the shell of the agent
- `yeah-destructive.el` — the structural refusal of destructive commands on the tree
- `yeah-emacs.el` — introspection and live editor tools
- `yeah-emcp.el` — the emacs__* tool surface
- `yeah-platform.el` — platform knowledge tools
- `yeah-undo.el` — per-tick undo boundary
- `yeah-trash.el` — the trash of the agent
- `yeah-say.el` — the progress notes the model tells the person
- `yeah-mask.el` — the masks of the secrets
- `yeah-risk.el` — the risk a tool carries
- `yeah-text.el` — the text of the harness is always valid UTF-8
- `yeah-xref.el` — the definitions of the kernel, walked like code

## Permissions

- `yeah-perm.el` — the permission rule system
- `yeah-approval.el` — asking, and answering
- `yeah-approval-ui.el` — approve or refuse one Yeah tool call
- `yeah-codes.el` — experimental programmatic tool calling
- `yeah-untrusted.el` — opening a file of an untrusted project

## What the model is told

- `yeah-todo.el` — the task list of a run
- `yeah-control.el` — queued human control of agent runs
- `yeah-input.el` — persistent pending user inputs
- `yeah-compose.el` — compose a prompt for Yeah
- `yeah-digest.el` — a digest of the project for the model
- `yeah-agent.el` — declarative agent presets
- `yeah-skill.el` — declarative agent skills and read-only resources
- `yeah-delegate.el` — delegate a task to a child agent
- `yeah-subagent.el` — sub-agent delegation

## Placements and the wire

- `yeah-placement.el` — attached, service and batch
- `yeah-product.el` — interactive Yeah journal
- `yeah-service.el` — a service Emacs running the Yeah harness
- `yeah-service-ui.el` — drive a service Emacs from the editor
- `yeah-service-log.el` — the chronology of service deaths at the data-home root
- `yeah-exit-writer.el` — closes runs that a service death left without a turn-end
- `yeah-client.el` — an ACP client for the editor
- `yeah-bridge.el` — the emacsclient bridge
- `yeah-acp.el` — ACP v1 agent over newline JSON-RPC
- `yeah-acp-vocabulary.el` — the vocabulary the ACP sides of Yeah share
- `yeah-wire.el` — shared stdio plumbing for the wire protocols
- `yeah-wire-socket.el` — the socket transport for Yeah's wire protocols
- `yeah-mcp.el` — MCP server over stdio
- `yeah-mcp-client.el` — MCP client for foreign tool servers
- `yeah-mcp-http.el` — the HTTP transport of MCP

## The person's entrance

- `yeah.el` — Yeah, the Emacs Agent Harness
- `yeah-faces.el` — semantic presentation primitives and the type of the surfaces
- `yeah-presentation.el` — semantic display markers of the journal
- `yeah-presentation-typography.el` — the type of the prose of a message
- `yeah-layout.el` — the one owner of Yeah's window geometry
- `yeah-type-scale.el` — the phone's type follows its window
- `yeah-markdown.el` — optional Markdown fontification
- `yeah-doctor-ui.el` — actionable Yeah diagnostics
- `yeah-mode-line.el` — the pulse of a session: state, model, usage
- `yeah-sidebar.el` — the session sidebar beside the transcript

## Families that are easy to confuse

- `yeah-proc.el` reads the state and the ticks of a process without a race;
  `yeah-process.el` runs the asynchronous shell processes and jobs.
- `yeah-session.el` is one append-only JSONL log; `yeah-sessions.el` is the
  sessions of a project (which logs there are, what they cost, how a run
  continues from an earlier point); `yeah-session-list.el` is the buffer that
  browses them; `yeah-session-mcp.el` is the MCP servers of one session.
- `yeah-run.el` is the context of one run; `yeah-run-context.el` is the facts
  the run binds while its tools run (a deliberate leaf); `yeah-run-status.el`
  is what the run has cost so far.
- `yeah-mcp.el` is an MCP *server* over stdio; `yeah-mcp-client.el` calls
  foreign MCP servers; `yeah-mcp-http.el` is the HTTP transport;
  `yeah-emcp.el` is the emacs__* tool surface; `yeah-session-mcp.el` holds
  a session's MCP servers.
- `yeah-subagent.el` is the child run itself (session, lineage, depth);
  `yeah-delegate.el` is the `delegate` tool a model calls, on agent presets.

97 files, one feature each (ELISP_BEST_PRACTICES §1.2).
