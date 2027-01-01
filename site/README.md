# Yeah — the site

The static site for Yeah, published by GitHub Pages from this directory.
There is no framework and no runtime dependency, and the one computation
on the road to publication is `scripts/site-numbers`, which rewrites the
numbers of the pages out of the tree (see *The numbers*): ten pages -- the
front page `index.html`; the five pages the split of 2026-12-26 made,
`how-it-works/`, `why-emacs/`, `install/`, `reference/` and `evidence/`;
and `journal/`, `comparisons/`, `benchmark/` and `mobile/` -- one
`styles.css`, one
`script.js`, the script of one page (`benchmark/bench.js`), a `sitemap.xml`
and the checked-in assets are the whole site.

## The fonts

The type of the frame is IBM Plex -- Sans for the prose, Mono for the
code and the chrome -- shipped as seven woff2 files in
`assets/fonts/` under the SIL Open Font License 1.1; the license text
travels with them (`assets/fonts/OFL-IBM-Plex.txt`). The system stacks
in `styles.css` stay behind the shipped families as fallbacks, and
`font-display: swap` keeps every page readable while the faces load.
The reasons for the choice are in `docs/SITE-DESIGN.md` (§ *The type,
2026-12-13*).

## Preview

```sh
cd site && python3 -m http.server 8000
# then open http://127.0.0.1:8000/
```

Any static server works. The page is readable and navigable with JavaScript
disabled: the menus are native disclosures, every tab is a real link, and the
windows carry a scroll margin that lands them under the chrome. JavaScript
adds the behaviour of the frame on top: one menu at a time, the smooth scroll,
the minibuffer, the incremental search, the live mode line, the history of the
windows and the theme. It does not reveal or generate content. The page of the benchmark is
the one place where a script draws (see below), and it draws only what
the exporter wrote under `benchmark/data/`.

## The diagrams

The eight pictures of the architecture are diagrams, not ASCII. Their sources
are in `diagrams/` (PlantUML), the pictures are in `assets/diagrams/`, and the
pipeline that draws them is `scripts/dev diagrams`. The page shows the light
picture by default and the dark one when the frame is in the dark theme; with
JavaScript disabled the light picture is shown and the page is readable.

## The numbers

The pages speak in measurements (a number carries its date and its
command), and the tree moves under a page that stands still: the
fixed-point share, the count of the claims and the count of the unit
tests were written by hand and grew stale the day the next wave landed.
`scripts/site-numbers` (`./scripts/dev site-numbers`) is the one writer
of those numbers: it derives them out of the checkout and rewrites the
regions of the pages that carry them,

    <!-- numbers:NAME:begin -->
    ... the rendered content, owned by the script ...
    <!-- numbers:NAME:end -->

Edit the page outside such a region only; the script owns the region,
the way the benchmark exporter owns the bench-snapshot region. The build
of the site (`.github/workflows/pages.yml`) runs the script before the
upload, so every deploy computes the numbers out of the tree it deploys,
and the workflow also runs when `waves/`, `spec.json` or `tests/unit/`
move -- a wave that lands without touching `site/` still refreshes the
numbers. The script counts what the checkout carries and never runs the
tests: what the build cannot measure (the pass of the unit suite, the
green of the map) is said by the page as the work of the ritual that
measures it, not as a number of the deploy. The historical numbers of
the journal papers carry their own dates and are not rewritten.

## Publication

`.github/workflows/pages.yml` deploys `site/` on every push to `main` that
touches `site/`, the workflow itself, `waves/`, `spec.json` or
`tests/unit/`; it rebuilds the numbers before the upload. The published
address is `https://11111000000.github.io/yeah/`.

To publish it by hand instead, point GitHub Pages at the `main` branch and
`/site` folder in the repository settings.

## The preview of the site

The title of the page and the title of the social card are the name of the
thing: **Yeah, Emacs Agent Harness**. Yeah reads as Y, E-macs, A-gent,
H-arness — a recursive acronym. The Y-combinator is not the expansion of the
name; it belongs to the sentence that explains the Y (`;; The Y is the
Y-combinator.`), and it is there that it lives.

The card (`assets/og.png`) is fetched by the social platforms from its URL,
and they cache it there. The `og:image` and `twitter:image` therefore carry an
absolute URL with a version query (`?v=2`): **when the card changes, render
the PNG again and bump the query**, otherwise the old picture keeps being
served.

## Design: the default frame of GNU Emacs

The page is not a page styled to look like Emacs; it is a frame, with the
anatomy a stock Emacs 30.2 has:

| Part of the page | Part of Emacs |
|---|---|
| the menu bar with File/Edit/Options/Buffers/Tools/Help | the menu bar of Emacs 30.2 |
| the strip of tabs above the text | the tab bar (Tab Bar mode) |
| the row of window tabs under the tab bar | the tab line (Tab Line mode) |
| the grey line under the tab line | the header line |
| the white area with the text | the buffer of a window |
| the narrow strip at the left of the text | the fringe |
| the grey75 bar at the bottom of the screen | the mode line of the frame |
| the line under it | the echo area, with the minibuffer in it |
| the grey bar under each section | the mode line of an inactive window |

The menu bar is the one of Emacs 30.2: `File`, `Edit`, `Options`, `Buffers`,
`Tools`, `Help`. The View and Go menus of Emacs 28 are gone — in 30 their
commands live under Options, and the buffers live under Buffers, which lists
the nineteen buffers of the frame and then `Next Buffer`, `Previous Buffer` and
`Select Named Buffer…`.

The tab bar is a mode that a stock Emacs leaves off; the site turns it on,
with the tab line under it. A tab of the bar is a *window configuration* and
its label is the buffer of the window that is selected in it -- on the site,
the pages: *scratch*, *journal*, *compare*. A tab of the line is a buffer
the window displays -- the windows of the page. The two lines are two
different things, and the site never mixes them.

The echo area is the window of the frame in which the message and the
minibuffer live, and its cursor stands where the text ends — right after
`M-x yeah` while the frame rests, and after what was typed while the
minibuffer is open. In Emacs the echo area *is* the minibuffer window of the
frame, and the cursor of a window stands at its point; the site had parked the
cursor at the far right of the row, which is not what Emacs does.

**The light theme is the default**, because a stock Emacs is light: a white
buffer, a grey75 mode line, a grey85 tab bar. The dark theme of the site is
`modus-vivendi`, the dark theme Emacs 30 ships, and it is offered in the Options
menu and in the button at the right of the menu bar. The choice is remembered.

Every colour is a face of Emacs 30.2; the reasoning and the measurements are in
[`../docs/SITE-DESIGN.md`](../docs/SITE-DESIGN.md).

Sections use hard rules and fixed-pitch rhythm rather than cards, shadows,
rounded pills or gradients. The architecture, the loop of a run and the
placements are diagrams; the roadmap uses Org status markers; status is
presented through the language of `yeah-doctor`.

The first screen stages no session at all: a staged transcript would be a
picture of a thing the page cannot prove. The only sessions the page shows
are the real ones, in the screenshots section.

The benchmark page presents the apparatus, the declared thresholds and the
summaries of the runs that were measured — with their dates, their sets and
their losses, and the chart of the measured runs. The per-run records stay
out of git by convention, and a published verdict waits on a full comparative
run on the standing set.

### The keys the frame answers

- `M-x` — the minibuffer, with the prompt `M-x `. It knows `yeah`,
  `yeah-doctor`, `open-file`, `find-file`, `switch-to-buffer`, `recenter`,
  `toggle-theme`, `split-window-below`, `toggle-frames` and `quit`; an unknown
  name is refused the way Emacs refuses it: `‘nope’ is not a valid command
  name`.
- `C-s` — incremental search in the buffer, with the prompt `I-search: ` and the
  count of the matches in front of it, `1/4 I-search: `. A search that finds
  nothing says `failing I-search: `. `Enter` keeps the match, `C-g` gives it up.
- `C-x b` — switch to buffer: the minibuffer asks `Switch to buffer: ` and
  `Tab` completes the name.
- `C-x 2` — split the frame: the two windows side by side. `C-x C-f` — open
  the File menu of the frame: the files of the repository are the files of
  the frame, and the menu is where they are.

The keys work with the keyboard and with the mouse. Focus is always visible.

### Typography

Two families, as Emacs itself has: `--font-mono` (fixed-pitch) for the chrome,
the code and the labels, and `--font-proportional` (variable-pitch) for the
prose, the way the Info manual and the welcome screen set them. No web font is
downloaded. Scale, weight and colour establish the hierarchy.

### Colour tokens

Every colour value is the value of a face of Emacs 30.2. The light theme is
the default theme of a stock Emacs (the base faces, no theme loaded); the dark
theme is `modus-vivendi`.

| Role | Face | Light | Dark |
|---|---|---|---|
| Buffer background | `default` | `#ffffff` | `#000000` |
| Default text | `default` | `#000000` | `#ffffff` |
| Mode line of the frame | `mode-line` | `#bfbfbf` | `#505050` |
| Mode line of an inactive window | `mode-line-inactive` | `#e6e6e6` | `#2d2d2d` |
| Header line | `header-line` | `#e6e6e6` | `#1e1e1e` |
| Tab bar | `tab-bar` | `#d9d9d9` | `#313131` |
| Fringe | `fringe` | `#f2f2f2` | `#1e1e1e` |
| Prose | `mode-line-inactive` fg / `fg-dim` | `#333333` | `#989898` |
| Links | `link` | `#4169e1` | `#79a8ff` |
| Comments | `font-lock-comment-face` | `#b22222` | `#989898` |
| Keywords | `font-lock-keyword-face` | `#a020f0` | `#b6a0ff` |
| Builtins | `font-lock-builtin-face` | `#483d8b` | `#f78fe7` |
| Types | `font-lock-type-face` | `#228b22` | `#6ae4b9` |
| Errors | `error` | `#ff5f5f` | `#ff5f59` |
| Warnings | `warning` | `#ff8c00` | `#fec43f` |
| Success | `success` | `#228b22` | `#44bc44` |

The diagrams of the site are drawn in the same tokens. The background of a
node is the background of a buffer, the arrow is the colour of the prose, and
the accents are the colours of the syntax: a keyword, a builtin, a type, an
error, a success. A picture is shipped for the light theme and for the dark
theme of the frame, and the page picks the one that matches the theme it is
in. Colour never carries the meaning alone: the shape, the line and the name
carry it as well, and every diagram has a caption and a text alternative.

Status never depends on colour alone: `PASS`/`OPEN`, `DONE`/`NEXT` and `+`/`!`
carry the same information in text. Focus indicators remain visible, the text
of the page keeps a contrast of at least 4.5:1 against its background, and
reduced-motion users get a static cursor.

## Assets

- `assets/logo.svg` — the mark: the Y that is the Y-combinator, drawn as the
  lambda of Emacs Lisp. The file is used as a mask, so the mark takes the
  colour of the face it stands for — a keyword is Purple in both themes.
  The parenthesized `(Yeah)` wordmark is HTML around this mark.
- `assets/favicon.svg` — the same mark on the white of a buffer, in the Purple
  of a keyword.
- `assets/og.svg` — editable 1200×630 source for the social preview.
- `assets/og.png` — the rendered preview used by the metadata. It is rendered
  from `og.svg`, so the two are the same picture; render it again whenever the
  SVG changes. No SVG renderer is needed to publish the site.
- `assets/diagrams/` — the pictures of the site, one per diagram and per theme
  of the frame. They are drawn from the sources in `diagrams/` and are checked
  in, so the page needs neither the tool nor a network.
- `../diagrams/` — the sources of the pictures, in PlantUML. They are the
  tool of the author, not a dependency of the site; the rule that keeps them
  and the pictures together lives in the repository.
- `sitemap.xml` — the pages of the site, for the machines that read
  them. It is written by hand and dated by hand: the site has no build
  step, and a sitemap that a script would have to build is a dependency
  the site refuses.

## The page of the benchmark

`benchmark/index.html` is seven windows of the frame, and every number in
them is read from `benchmark/data/` by `benchmark/bench.js`: the
scoreboard (the head to head of the latest full run of each harness, the
same measures on a dial, every task with the side that was faster, a
table of the full runs of the standing set, the rest of the history
folded, a card per run), the race of the harnesses against each other,
every task against the runs, what a task costs in the lane of its
harness, the journal of one task as a list of steps, and the whole
session of both harnesses side by side.

The comparison is a match-up: the latest full run of Yeah and the latest
full run of the competitor on one task set and one model. When Yeah ran
alone in its newest run, the competitor keeps its own latest run and every
window says that the two were measured in different runs. Under each bar
of the head to head stands the spread of the same harness over its other
full runs on the set; a tick marks the better side, and the tick is pale
when the runs of the two overlap.

The charts are SVG the script builds itself — no chart library, no
network — in the tokens of the frame, and each carries its numbers as a
table. The page types no number of a run by hand, and a check holds the
page to that and to the rest, nineteen tests under Node, the last of
which boots the page itself on the published data
(`tests/checks/check-the-benchmark-page-draws-what-the-runner-wrote.sh`).

The data is written by `bench/export-site.el` (`./scripts/dev bench --export
RUN-ID`, see `bench/README.md`): `data/index.json`, `data/history.json`,
`data/tasks.json`, one `<run>.json` per run and `<run>/sessions/` with the
journals. The same command rewrites the static picture of the page — the
region between `<!-- bench-snapshot:begin -->` and
`<!-- bench-snapshot:end -->` — which is what a reader without JavaScript
sees: the latest full run of Yeah beside the latest full run of the
competitor, a glyph per task, the table of the runs. Edit the page
outside that region only; the exporter owns the region.

## Content discipline

The text comes from the repository's own documents and states the product at
the level its evidence supports. The public alpha gate and protocol limits stay
visible. Where the repository is unfinished, the site says so in **Status**.
When test counts change, update the site from an actual local run, not from
memory; a website claim is not itself evidence.
