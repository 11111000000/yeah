# The views of a session

> The journal is the truth; a view is a projection of it.  This document
> fixes what each journal record becomes in each view, so the person sees
> a conversation first and the machinery of the run only when asked.

Yeah projects the append-only journal of a session into an Emacs buffer
(`lib/yeah-ui.el` builds the blocks, `lib/yeah-journal.el` renders them).
Since 2026-12-05 the projection holds two views of the same records and
no renderer ever prints a raw record.

## The two views

| | Chat view (default) | Journal view |
|---|---|---|
| What it is for | reading the work as a conversation | auditing what the run actually recorded |
| Messages, reasoning, tools, approvals, finish, errors | shown | shown |
| Bookkeeping (input-queued/taken, turn-start/end, usage-summary, todo) | dim one-liners, or hidden — `yeah-journal-bookkeeping` | dim one-liners, always |
| Unknown or uncorrelatable records | dim one-liner naming the event | dim one-liner naming the event |

Switch: `v` (`yeah-journal-toggle-view`) flips the buffer between the
views; the header line names the current one.  The journal keeps every
record in both views — the view is a projection, not a filter of the
log itself.

## Record → block

| Journal record | Block kind | Chat view |
|---|---|---|
| user-message | `:user` | `* User` + text |
| assistant-message | `:assistant` | `* Yeah` + text |
| reasoning | `:reasoning` | `* Reasoning` + text |
| tool-request / tool-end | `:tool` in `:activity` | tool line with state |
| permission-request / decision | `:approval` | `* Approval` |
| finish | `:finish` | `* Finished` + summary |
| error / cancel / steering / nudge / retry / unfinished / compaction / pruning / spawn / child-end / input-withdrawn | own kind | their block |
| input-queued, input-taken, input-recovered | `:bookkeeping` | `· prompt queued` etc. |
| turn-start, turn-end | `:bookkeeping` | `· turn started` / `· turn completed` |
| usage-summary | `:bookkeeping` | `· N in / M out total · model` |
| todo | `:bookkeeping` | `· todo: D of N done` |
| usage | no block (accumulated into the header usage) | — |
| header, session-model | no block (session metadata) | — |
| anything else, uncorrelatable | `:event` | `· <type> event` |

No block of any kind renders its record with `%S`.  A record the
projection cannot interpret still shows up — as a dim line that names
its type — so an unknown event is visible, not invisible.

## Configuration

- `yeah-journal-default-view` — `chat` (default) or `journal`; the view
  a buffer opens in.
- `yeah-journal-bookkeeping` — `dim` (default; bookkeeping as quiet grey
  lines in the chat view) or `hide` (bookkeeping appears only in the
  journal view).
- `yeah-product-compose-on-open` — when non-nil (default), a session
  with no person message yet opens the composer first: the input is the
  first thing on the screen, not something to guess at.  A resumed
  session opens the transcript instead.

## Input

The transcript buffer is read-only by design.  The composer
(`lib/yeah-compose.el`) is the way text enters a session: `a` opens it
for a new prompt, `s` for steering, the menu (`?`) carries both, and
`M-x yeah-ask` works from anywhere.  The header line of every journal
buffer names these keys.
