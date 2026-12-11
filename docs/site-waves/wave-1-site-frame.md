# Wave 1 — the site-level frame

> Scope: `site/`, `site/script.js`, `docs/SITE-DESIGN.md`.
> Prerequisite of nothing, blocked by nothing. The first wave of the
> site-harmony plan; waves 2 and 3 build on the structure it puts in place.

## Goal

The site becomes one Emacs frame instead of three unrelated pages that each
draw one. Pages are buffers (`*scratch*` = `/`, `*journal*` =
`/journal/`, `*compare*` = `/comparisons/`); the sections of the main page
are the windows of one buffer. The tab bar, the Buffers menu and the frame
itself stop resetting at a page boundary, the File menu stops being the
site map, the benchmark gets exactly one public address, and the first
screen stops offering eight equal doors.

## Model

- **The tab bar of every page begins with the three site buffers.**
  `*scratch*` links to `/` (from the secondary pages: `../`), `*journal*`
  to `journal/` (`../journal/` from the secondary pages), `*compare*` to
  `comparisons/`. The tab of the current page is `aria-selected="true"`.
  On `/`, a separator follows the site tabs and the nineteen window tabs
  (`*diff*` … `*about*`) stay after it: a reader keeps the quick path, and
  the reading of a window tab stays what `docs/SITE-DESIGN.md` says it is.
  On `/journal/` and `/comparisons/` the site tabs (plus the `+` that
  opens the Buffers menu, which wave 1 puts on every page) are the whole
  strip; the window tabs of `/comparisons/` (`*taxonomy*` … `*conclusion*`)
  follow the separator exactly as on `/`.
- **The Buffers menu of every page is the complete site map.** It lists the
  three site buffers as real links (a buffer switch is a page turn —
  exactly what `switch-to-buffer` does to a window), a separator, the
  `data-buffer` windows of the current page as anchors, a separator, then
  `Next Buffer`, `Previous Buffer` and `Select Named Buffer…`.
- **Next/Previous Buffer walk the site list.** `stepBuffer` in
  `site/script.js` walks the three site buffers cyclically (a page load,
  as in Emacs a buffer switch re-fills the window); the windows of the
  current page stay reachable through the tab bar, the Buffers menu and
  `C-x b`, which completes over both levels.
- **The File menu holds files, not pages.** `Open Journal…` and
  `Open Comparison…` leave the File menu; their honest home is the Buffers
  menu. The pun is retired, not moved: the joke was that a page is a file,
  and the joke is what confused the reader. `docs/SITE-DESIGN.md` § the
  decisions records the change.
- **The benchmark has one address: `#bench`.** The hero button, the Tools
  menu and the footer all lead there; `bench/README.md` on GitHub stays
  what it already is inside the section — the link named *methodology*.
  The footer stops sending the reader to a different site for the same
  noun.
- **The footer is the plain-language layer.** It lists the site the way a
  person who never opened Emacs reads it: Site, Comparison, Journal,
  Benchmark, GitHub. No buffer names, no metaphor — the second layer that
  `docs/SITE-STYLE.md` allows and the frame needs.

## File-by-file changes

### `site/index.html`

1. **Tab bar (lines ~186–205).** Before the first window tab insert the
   three site tabs: `<a class="tab tab--site" role="tab"
   href="#top" data-buffer="*scratch*" aria-selected="true">` — on `/` the
   scratch tab is the current page, so it points at `#top`; `*journal*`
   and `*compare*` point at `journal/` and `comparisons/` with
   `aria-selected="false"`. After the three, a `tab--sep` separator, then
   the existing nineteen tabs unchanged.
2. **Buffers menu (lines ~117–143).** Above the current list, a first
   group: `*journal*` → `journal/`, `*compare*` → `comparisons/` (and
   `*scratch*` → `#top`, already the first entry in spirit). Then the
   existing nineteen entries, unchanged.
3. **File menu (lines ~76–88).** Remove `Open Journal…` and
   `Open Comparison…`. What remains is files: README, LICENSE, spec.json,
   the repository.
4. **Hero (lines ~268–276).** One primary button — `install alpha`; two
   secondary — `see it work` (`#screenshots`) and `compare`
   (`comparisons/`, new). The other five actions (`extend it`,
   `the journal`, `benchmark`, `read vision`, `read architecture`,
   `release v0.10.2`) become a quiet links row under the buttons
   (`hero__links`, plain underlined text), not buttons.
5. **Footer (~1646–1653).** Add `Comparison` → `comparisons/`; change
   `Benchmark` → `#bench`; keep `Journal`; the rest unchanged. The footer
   link labels are plain words, not buffer names.

### `site/journal/index.html`

1. **Tab bar (~86–87).** Replace the single `*journal*` tab with the three
   site tabs (`*journal*` selected, pointing at `#top` of this page; the
   others at `../` and `../comparisons/`), keep the `+`.
2. **Menus (~47–70).** Add the Buffers menu with the same shape as on `/`:
   the three site buffers, the windows of this page (`*journal*`, and
   `*paper*` once wave 2 makes the paper a section), the three commands.
   Add the Options menu (theme entries) or keep the theme button only —
   decision: add the Options menu, so the frame is the same everywhere;
   the theme button stays as the shortcut.
3. **File menu.** `Open Site…` and `Open Comparison…` leave; the Buffers
   menu owns them. README and the repository stay.

### `site/comparisons/index.html`

1. **Tab bar (~87–94).** The three site tabs first (`*compare*` selected),
   the separator, then the existing seven window tabs, then `+`.
2. **Menus.** The same Buffers and Options menus as the journal page; the
   File menu keeps the comparison source file and the repository.

### `site/script.js`

- `stepBuffer` (Next/Previous Buffer) walks the site buffers
  (`*scratch*`, `*journal*`, `*compare*` — a real navigation, not a
  scroll) and falls back to the window tabs only inside the page when a
  window tab is selected. Simplest honest reading: the commands walk the
  site list; the windows are `C-x b` and clicks.
- `openBuffersMenu` already works once every page has
  `[data-menu="buffers"]`.
- The site tabs need no JavaScript: they are real links. `goTo` keeps
  serving the window tabs and the anchor items of the Buffers menu.

### `site/styles.css`

- `.tab--site` (the three site tabs): same face as a window tab, the
  current one selected; `.tab--sep`: a 1px divider with the face of the
  tab bar.
- `.hero__links`: the quiet row for the demoted hero actions.

### `docs/SITE-DESIGN.md`

- Update the Buffers-menu decision (the nineteen windows become the
  second group under the three site buffers) and name the retirement of
  the File-menu pun. The design document owns departures; this wave makes
  two, and both are named there.

## New claims and falsifiers

```sh
mathc add site-tab-bar-everywhere \
  "every page of the site carries the same three site tabs" \
  "site" \
  "a page whose tab bar lacks one of *scratch*, *journal* or *compare*" \
  fact \
  --requirement "verifier:./scripts/dev check tests/checks/check-site-frame.el" \
  --control "remove the *compare* tab from site/journal/index.html"

mathc add buffers-menu-is-the-site-map \
  "the Buffers menu of every page lists the site buffers and the windows of that page" \
  "site" \
  "a page whose Buffers menu omits a site buffer or one of its data-buffer windows" \
  fact \
  --requirement "verifier:./scripts/dev check tests/checks/check-site-frame.el" \
  --control "remove the *paper* entry from the Buffers menu of the journal page"

mathc add benchmark-has-one-address \
  "the benchmark label leads to exactly one destination" \
  "site" \
  "two different hrefs behind the benchmark label on any page" \
  fact \
  --requirement "verifier:./scripts/dev check tests/checks/check-site-one-address.el" \
  --control "point the footer Benchmark link at bench/README.md on GitHub"
```

## Checks

One new canary, `tests/checks/check-site-frame.el`, run by
`./scripts/dev check`. It parses the three HTML files (pure Elisp, no
network, no browser) and asserts:

1. every page has the three site tabs with the right hrefs and one
   `aria-selected="true"`;
2. every page has a Buffers menu containing the site buffers and every
   `data-buffer` element of that page;
3. no File menu links to `journal/` or `comparisons/`;
4. the footer has `Comparison` and `Benchmark`, and `Benchmark` points at
   `#bench`;
5. the hero has exactly one `button--primary`.

A check that cannot fail is a comment: each assertion above has a control
in the `mathc add` commands that breaks it by a single deletion.

## Risks and invariants

- **Twenty-two tabs on `/`.** The strip scrolls; the site tabs come first
  so they never scroll away. If the strip feels heavy, the fallback is
  named here: keep the three site tabs and move the nineteen window tabs
  into the Buffers menu only — decided after the wave is seen, not before.
- **No-JS readability is preserved**: the site tabs and the Buffers menu
  are real links; the window tabs stay buttons until wave 2 (known,
  bounded).
- **Emacs verisimilitude**: a buffer switch is a page turn — honest; the
  window tabs keep the reading of `docs/SITE-DESIGN.md`.
- **No new runtime dependency, no build step, theme persistence
  untouched.**

## Step order

1. The three HTML pages: tab bar, Buffers menu, File menu.
2. `site/script.js`: `stepBuffer` over the site list.
3. Hero and footer of `/`.
4. `tests/checks/check-site-frame.el` + `mathc add`.
5. `docs/SITE-DESIGN.md`: the two named departures.
6. `./scripts/dev gate-fast` + `./scripts/dev map`, then the merge
   ritual of the repository.

## Estimate

4–6 hours.

## Definition of done

- The three pages show the same three site tabs; the current page's tab is
  selected.
- The comparison is reachable from the tab bar, the Buffers menu, the hero
  and the footer — four doors, one destination.
- `Benchmark` on the page has one href; GitHub is only the methodology
  link inside `#bench`.
- The check is green and has bitten under its control.
