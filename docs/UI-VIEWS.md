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
| Messages, reasoning, tools, finish, errors | shown | shown |
| Approvals a person answered | shown | shown |
| Approvals the rules allowed without a question (`:auto`) | hidden — machinery, not conversation | shown |
| Bookkeeping (input-queued/taken, turn-start/end, request-started, permission-auto, usage-summary, todo) | dim one-liners, or hidden — `yeah-journal-bookkeeping` | dim one-liners, always |
| Unknown or uncorrelatable records | dim one-liner naming the event | dim one-liner naming the event |

Switch: `v` (`yeah-journal-toggle-view`) flips the buffer between the
views; the header line names the current one.  The journal keeps every
record in both views — the view is a projection, not a filter of the
log itself.

An auto allow settles the request it answers.  The asynchronous road
(the attached and mobile placements) writes the `permission-request`
before it asks the answerer, and an answer that comes at once with no
question is journaled as one `permission-auto` record instead of a
decision; the projection reads that record as the answer to the request
of the same `tool_call_id`, so the approval becomes `approved` and the
run reads `running`, not a question forever owed.  The phone walk of
2026-12-29 read `awaiting-approval·20` for twenty auto-allowed calls
before this settle existed.  Such an approval carries `:auto`, and the
chat view hides it as a grant nobody was asked about; a question a
person answered stays in the conversation.  `request-started`, the
boundary of a model request, is bookkeeping too: a quiet line the chat
toggle governs, not a generic event name on every request.

## The surfaces of a session

One projection speaks through three surfaces, and each surface has one
job.  A feature that cannot say which surface it belongs to is a
feature that will put its text on all of them until none of them is
readable.

| Surface | Its job | What it carries |
|---|---|---|
| Header line | identity | the brand, the short title, the current view, the hint that opens the menu |
| Mode line | pulse | composed like a NANO line: the state reads first, in the color of its criticality and strong, the model follows dimmed, and the token usage in human units stands at the right edge (`yeah-presentation-mode-line`); without it the parts follow one another from the left; and, while the reading place is above the end, how many lines of the transcript stand below it (`yeah-presentation-below`).  The state and the standing-grants word carry their decoration icon when `yeah-icons` and the display can be trusted with one |

The mode line of the journal stays this plain pulse by design (the
owner's decision of 2026-12-24): a person's Emacs may carry its own
mode line, and the kernel owes no fancy paint here.  Richer visual
compositions -- zones, curved connectors -- are the mobile build's
own layer (`yeah-look` in the yeah-mobile repository), not a kernel
feature; anything visual the kernel adds later must answer a
presentation toggle of the `yeah-presentation` group -- on by
default, as the owner set the presentation layer on 2026-12-24 (the
toggles of waves i225 onward), and off in one setting for the person
whose own mode or theme already paints the surface.
| Sidebar | navigation | the sessions of the project with their state and recency, the marker of the session the journal reads |

The header fits the width it is asked to fit: the identity and the
menu hint survive every usable window, the full key hints ride only
when the window is wide enough to hold them, and the metadata the
header once printed as columns (project, placement, profile, model)
rides in the tooltip of the title.  The sidebar is a side window
(`l` in a journal toggles it, RET opens a session, `g` refreshes, `q`
closes it): it never takes the place of the transcript, and it never
polls -- it refreshes on demand and on the note an open journal leaves.

## Record → block

The transcript is a conversation with machinery, not an Org document:
the outline stars stay in the buffer text (folding and navigation
keep working), but on the display the presentation layer
(`lib/yeah-presentation.el`) draws semantic markers instead — `»`
for the person, `●` for Yeah, `▸` for the machinery of the run, one
column of indent per outline level.  A display that cannot be trusted
to draw a glyph, and the Android build always, keeps the literal
stars; `yeah-presentation-markers` nil keeps them everywhere.

The prose of a message is typed in the chat view alone
(`lib/yeah-presentation-typography.el`): where the display has a second
font it can trust, the words read in `variable-pitch` while code,
tables and pasted blocks keep the fixed pitch; a line that opens with
hashes is a heading — the hashes dim and the title stands taller by its
level; a line that opens with `>` leans; a span between backticks shows
as code.  The pass adds faces to a copy of the text and changes no
character, so the journal view shows the words exactly as they were
recorded.  It needs no package: the optional Markdown adapter
(`yeah-journal-fontify`) still paints bold, italics and links where
`markdown-mode` is installed, and a heading keeps the height the pass
gave it.

| Journal record | Block kind | Chat view |
|---|---|---|
| user-message | `:user` | `» User` + text |
| assistant-message | `:assistant` | `● Yeah` + text |
| reasoning | `:reasoning` | ` ▸ Reasoning` + text |
| tool-request / tool-end | `:tool` in `:activity` | ` ▸` tool line: state chip, duration, result count; the body draws as a block, a diff paints its lines |
| permission-request / decision | `:approval` | ` ▸ Approval` |
| finish | `:finish` | `▸ Finished` + summary |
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
- `yeah-journal-activity-fold` — `collapsed` (default) or `expanded`.
  In the chat view a contiguous group of tool calls then opens as one
  `Activity` heading with its call count, failed count and running
  state; `TAB` opens the rows, and each row keeps its own body fold.
  `expanded` keeps the old rows.  The journal view is the audit and
  never folds a group.  A person's choice of group fold survives a
  live replacement of that activity.
- `yeah-journal-fontify` — when non-nil (default), the Markdown of an
  assistant answer is fontified in the chat view; the journal view stays
  raw, because it is the audit of what was recorded.
- `yeah-journal-links` — when non-nil (default), a web address in the
  words of the person or of Yeah is a button in the chat view: RET on
  it, or a click on one, opens it with `browse-url`.  The punctuation
  that closes the sentence — a bracket, a dot — is not part of the
  address.  The journal view keeps the address as text: it is the
  audit.
- `yeah-journal-spinner` — when non-nil (default), a live run shows an
  animated indicator and its elapsed time in the mode line; the
  indicator stops when the run stops.  It is a display, not a poll: no
  process is watched and no log is read.
- `yeah-faces-install-icons` (interactive) — puts the decoration font
  of Yeah (Symbols Nerd Font Mono) into the person's own fonts
  directory and refreshes the font cache; the icons of the mode line
  and the journal render where the font is.  No root, no system
  configuration, and `yeah-icons' stays what it was.
- `yeah-presentation-dividers` — when non-nil (default), the frames that
  show a journal draw one-pixel window dividers, right and bottom, in the
  color of the person's `window-divider' face; off restores what the
  frame carried.
- `yeah-presentation-mode-line` — when non-nil (default), the mode line
  of a journal is composed like a NANO line: the state reads first, in
  the color of its criticality and strong, the model follows dimmed, and
  the token usage stands at the right edge of the window.  A width below
  the two lengths keeps one space: a narrow window reads the pulse first
  and the metrics yield.  Set this to nil to keep the parts following one
  another from the left.
- `yeah-presentation-below` — when non-nil (default), the mode line of
  a journal says how far below the reading place the transcript goes
  on: an arrow and the count of lines where the display can be trusted
  with the arrow, the count in words elsewhere, and nothing at the end
  of the transcript, where the journal follows a new output on its
  own.  The count is taken once per change of the buffer and of the
  place; the mode line may ask as often as it redraws.
- `yeah-presentation-markers` — when non-nil (default), the journal
  draws semantic markers (`»`, `●`, `▸`) in place of the outline stars;
  the stars stay in the buffer text, and an undrawable glyph (or the
  Android build) falls back to the stars themselves.
- `yeah-presentation-chips` — when non-nil (default), a status label
  draws as a chip: the semantic face inside the box of
  `yeah-faces-chip`; the text is the same either way, and a display
  that cannot draw boxes draws the text alone.
- `yeah-presentation-counters` — when non-nil (default), a tool line
  counts the lines its result holds (`· 12 lines`); the count is the
  record's own count, not the display's, because the display
  truncates and the record keeps the whole result.
- `yeah-presentation-blocks` — when non-nil (default), the body of a
  tool result draws as a block: the background of
  `yeah-faces-block` behind the whole body, the way a source block
  of Org reads.  The words, their faces and their fallbacks stay
  exactly what they were.
- `yeah-presentation-diffs` — when non-nil (default), a tool result
  that is a diff paints its lines: added, removed and hunk lines take
  the standard faces of `diff-added', `diff-removed' and
  `diff-hunk-header'.  The diff is recognized by its structure -- a
  hunk header or a diff command -- never by a plus or a minus alone,
  because a log that talks about additions is not an addition.
- `yeah-presentation-margins` — when non-nil (default), the transcript
  centers in its window: `yeah-presentation-body-width` (100) columns
  of text, equal margins on a graphic display that can spare the body
  plus a breathing edge of four columns on each side.  The margins
  follow the window configuration and never touch the terminal, the
  phone or the narrow window, which read the text edge to edge.
- `yeah-presentation-typography` — when non-nil (default), the chat
  view sets the type of the prose of a message.  Each part yields on
  its own: `yeah-presentation-prose-pitch` (on) reads the words in
  `variable-pitch` on a display with a second font it can trust — never
  a text terminal, a frame with one font or the Android build, whose
  fallback would box the letters a proportional font lacks;
  `yeah-presentation-headings` (on) dims the hashes of a heading and
  stands its title taller (`yeah-faces-prose-heading-1` 1.3, `-2` 1.15,
  `-3` 1.05 and deeper); `yeah-presentation-quotes` (on) dims the marker
  of a quotation and leans its words; `yeah-presentation-code` (on)
  gives inline code `yeah-faces-code` and dims the line of a fence;
  `yeah-presentation-line-spacing` (0.1, a fraction of the line height)
  lets the lines breathe on a graphic display, and nil keeps the
  spacing of the frame.  Code keeps the fixed pitch whatever the
  switches say.
- `yeah-type-scale` — when non-nil (default), the phone steps the
  default type down in a small frame: one step
  (`yeah-type-scale-step`, 0.9) while the frame is merely short or
  narrow, the floor (`yeah-type-scale-floor`, 0.8) while it is tiny,
  and never below `yeah-type-scale-minimum-height` (10pt), so a small
  window reads smaller, never microscopic.  The measure is the frame's
  pixel grid read at the base type — the scale cannot move its own
  answer — and the type climbs back when the window grows.  Only the
  Android build on a graphic display applies it; a desktop frame keeps
  the person's type.
- `yeah-faces-mono-family` — `"Fira Code"` (default): the fixed-pitch
  family every Yeah surface reads in — the journal, the composer, the
  sidebar, the approval and the doctor views — and
  `yeah-faces-prose-family` — `"Fira Sans"` (default): the family
  `variable-pitch` answers inside them.  Both ride a remapping that is
  local to the buffer; the frame keeps its own font.  A display that
  does not carry the family keeps the type of the frame, and nil keeps
  it everywhere.
- `yeah-product-compose-on-open` — when non-nil (default), a session
  with no person message yet opens the composer first: the input is the
  first thing on the screen, not something to guess at.  A resumed
  session opens the transcript instead.

## Reading the transcript

The transcript is for reading before it is for anything else, and the
keys of reading are named in the header line when the window is wide
enough and in the menu (`?`) always.

- `n` and `p` walk from block to block; `TAB` folds and unfolds the
  machinery under point: on an `Activity` heading it opens the group
  of calls, and on a call it opens that call's arguments and result;
  `RET` opens the block at point through the driver of the session.
- `w` (`yeah-journal-copy-at-point`) copies the body of the section at
  point — the innermost heading at or above point: the words the
  person said, the words the run answered, the arguments and the
  result of one call, the whole of an activity when point is on its
  heading.  The heading line, the rule that separates the turns, the
  markers and every text property stay behind; the words reach the
  kill ring as they were recorded.  The key is the key of Magit for
  the value of a section.  A quiet one-line event is its own body,
  without its dot; outside every block, or on a section without a
  body, the command says so and copies nothing.
- A heading is a line the renderer tagged, never a line that looks
  like one: a message that begins with a Markdown bullet keeps its
  first line in the copy.
- In the chat view a web address of a message is a thing a person
  presses (`yeah-journal-links`): RET, a click, the finger and the
  stylus of a phone open it in the browser the person chose, and a
  swipe that only began on it opens nothing -- the one road of a
  pressed thing (`yeah-faces-press-keymap`), which the answers of the
  approval view and the rows of the ledgers take too.  The journal
  view presses nothing.

## Input

The transcript buffer is read-only by design.  The composer
(`lib/yeah-compose.el`) is the way text enters a session: `a` opens it
for a new prompt, `s` for steering, the menu (`?`) carries both, and
`M-x yeah-ask` works from anywhere.  The header line of every journal
buffer names these keys.

Closing a journal that holds a live run ends the run honestly: the
attached driver cancels the live turn and names the reason, so the
journal ends with a cancel record and never reads `running` again.  A
session that still reads `running` in the list or the sidebar carries
the question its record cannot answer -- "the run may be dead" -- in
the tooltip of its state, never the lie of liveness.

The composer carries the same visual language: a display-only frame
(`yeah-faces-frame`) rides on an overlay around the prompt -- the text
the person copies keeps its own shape, and an erased buffer takes the
frame back; the explicit context is a pill in its header line (the kind with its icon, the value truncated
into a tooltip), and an `@`-mention in the prompt text completes to the
files of the project and the live buffers (`C-M-i`, bounded at two
hundred candidates).  The completion replaces only what follows the
`@`, so the mention keeps its marker.

## The visual language

The presentation rides on the semantic primitives of `lib/yeah-faces.el`
and never on hard-coded colors: icons are optional decoration, and every
label keeps its readable text when `nerd-icons`, the display or the font
is unavailable.

- Headings carry the icon of their role: `* <icon> User`,
  `* <icon> Yeah`, `* <icon> Reasoning`, and the state headings
  (`Finished`, `Error`, `Cancelled`, `Not finished`) carry the icon of
  their state.
- A message heading shows the clock its journal record wrote
  (`* <icon> User · 13:06`); no timezone is converted — the transcript
  keeps the clock the journal wrote.
- A turn is separated from the next by a dim rule, and the body of a
  message carries a hanging indent: the wrapped lines align under the
  body, not under the heading.  The prefixes are display-only — the
  text a person copies keeps its own shape.
- A contiguous group of calls is one heading in the chat view:
  `* <icon> Activity · 12 calls · 1 failed` — collapsed by default so
  the words of the conversation stay on the screen.  `TAB` opens the
  rows; `TAB` on a row opens its arguments and result.  The journal
  view stays unfolded: it is the audit.  An approval the person still
  owes remains visible beside the group.
- A live run is announced in the header line with the elapsed time, and
  the announcement stops with the run.
- A web address in the words of a conversation is a button in the chat
  view: RET or a click opens it, and the bracket or the dot that
  closes the sentence is not part of it.
- While the reading place is above the end of the transcript, the mode
  line says how many lines stand below it (`↓ 42`, or `42 below` where
  the display cannot be trusted with the arrow); at the end it says
  nothing.
- The approval view names the risk the tool declares
  (`risk: write`), prints its arguments as `key: value` lines with the
  full value in the tooltip, and offers every kernel answer as a button
  beside its key.  A tool that declares no risk reads as
  `risk: unknown` — an unknown declaration never softens the rule.

### The type of a surface

Every Yeah surface reads in the same type: `yeah-faces-adopt` runs when
its mode starts and remaps `default` and `fixed-pitch` to
`yeah-faces-mono-family` and `variable-pitch` to
`yeah-faces-prose-family` — for the Fira pair the owner chose on
2026-12-24.  The remapping is local to the buffer and carries a family
and nothing else: the height, the weight and the colors stay the
frame's, so `yeah-type-scale` still steps a small phone frame down
under it (measured on a frame of Emacs 30.2: 26 px to 18 px with the
frame).  A family the display does not carry is not remapped — a
missing name is not neutral, the display would draw the buffer in
whatever font it substitutes — and the kernel never changes the font of
the frame itself.

The ligatures the owner accepted (2026-12-25): HarfBuzz shapes the code
inside a message as it will — Fira Mono was weighed for the mono and
declined — and the kernel carries no switch for shaping.  The site
keeps its own rule: the rules that wear its mono stack turn the
ligatures off there.

The ACP surface is untouched: these are projections of the same journal
into the Emacs buffer.  A client that speaks the wire sees the records,
not the rendering.
