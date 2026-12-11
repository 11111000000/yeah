# Wave 1 — the two lines of tabs: the tab bar of the pages, the tab line of the windows

> Scope: `site/index.html`, `site/journal/index.html`,
> `site/comparisons/index.html`, `site/styles.css`, `site/script.js`,
> `tests/checks/check-site-frame.el`, `tests/checks/check-site-windows.el`,
> `docs/SITE-DESIGN.md`, `site/README.md`.
> Blocked by nothing; waves 2 and 3 build on the anatomy it puts in place.

## Goal

The owner's verdict of 2026-12-11: the one-line tab strip — three site tabs,
a separator, nineteen section tabs — reads as a web navigation bar, not as
Emacs, and it is unclear what the tabs are. The repair is not styling; it is
anatomy. Stock Emacs has two different lines, and the site conflated them:

- the **tab bar** shows *window configurations* — for the site, the pages:
  `*scratch*`, `*journal*`, `*compare*`;
- the **tab line** shows the buffers the selected window displays — for the
  site, the windows of the current page.

After this wave the frame reads, from top to bottom: menu bar → tab bar
(pages) → tab line (windows of the page) → header line → buffer.

## Measured evidence (Emacs 30.2, installed, asked)

```sh
E=/nix/store/bgfi11nshqcyrc6ppyrr6b4dq61a31wk-emacs-30.2/bin/emacs
$E -Q --batch --eval '(princ (format "%S" (get (quote tab-line) (quote face-defface-spec))))'
```

- `tab-line` = `:inherit variable-pitch :height 0.9 :background "grey85"
  :foreground "black"` — measured 2026-12-11.
- `tab-bar` = `:inherit variable-pitch :background "grey85" :foreground
  "black"` — matches `docs/SITE-DESIGN.md`.
- `tab-bar-tab` (the selected tab) = inherits tab-bar + `:box (:line-width 1
  :style released-button)` — the raised look the site already gives the
  selected tab.
- `tab-bar-tab-inactive` = inherits tab-bar-tab, `:background "grey75"`.
- The docstring of `tab-line-mode`, measured the same way: "each window
  displays a tab line on its top screen line … a row of tabs … to have the
  window display the buffer whose name is shown on the button" — the tab
  line belongs to the window, and it names buffers.

So the two lines differ in kind (configurations vs buffers), not really in
colour: both bars are grey85, the tab line is 90 % height, inactive tabs sit
on grey75, the selected tab wears the released-button box.

## Model

- **Row 1 — `.tab-bar` — the pages.** Exactly three tabs and the `+`:
  `*scratch*` → `/` (`../` from the secondary pages), `*journal*` →
  `journal/`, `*compare*` → `comparisons/`, then `.tab--new` (`+`, opens the
  Buffers menu). Each page ships its own row 1 with its own tab marked
  `aria-selected="true"` — page state is static markup, no JavaScript
  needed. The `.tab--site` class may stay as the hook, or die: after the
  split there is nothing to distinguish, and the plan lets it go.
- **Row 2 — `.tab-line` — the windows of the page.** Main: the nineteen
  window tabs (`*diff*` … `*about*`) as real anchors. Comparisons: the seven
  windows. Journal: `*journal*` and `*paper*`. The tab of the window under
  the reader carries `aria-selected="true"`, exactly what the single strip
  tracks today (`currentWindow()` in `site/script.js`).
- **`C-x b` completes over the windows of the current page** — buffer
  semantics; the pages are not buffers to `switch-to-buffer`, they are tabs.
  The Buffers menu remains the map of the whole site (pages, separator,
  windows), so nothing loses its second door.
- **Narrow screens.** Each row scrolls horizontally by itself; the row of
  pages is short and never scrolls in practice. The Buffers menu stays the
  overflow.

## File-by-file changes

1. `site/index.html`, `site/journal/index.html`, `site/comparisons/index.html`
   — replace the single `.tab-bar` strip with the two elements: `.tab-bar`
   (pages + `+`) and the new `.tab-line > .tab-line__tabs` (windows). Real
   `<a>` links everywhere, `role="tablist"`/`role="tab"` as today, one
   `tablist` per line.
2. `site/styles.css` — new section "2b. The tab line": the `--face-tab-line`
   variables (grey85/black, height 0.9 of the tab bar row height), inactive
   windows on grey75, the selected window with the released-button box as
   today; `.tab--sep` and `.tab--site` removed with the strip; the two rows
   stay `position: sticky` and stack in the measured order.
3. `site/script.js` — `tabs` splits into `siteTabs` (row 1; static state, no
   listeners needed beyond being links) and `windowTabs` (row 2; the current
   listeners move here unchanged); `completeBuffer` completes over
   `windowTabs` names; `openBuffersMenu` unchanged; `stepBuffer` walks the
   windows of the current page (unchanged), pages are switched by row 1.
4. `tests/checks/check-site-frame.el`, `tests/checks/check-site-windows.el`
   — the frame contract asserts two lines: row 1 holds exactly the three
   page links and the `+`; row 2 holds exactly the `data-buffer` windows of
   its page; no page ships a strip that mixes them.
5. `docs/SITE-DESIGN.md` — new section "The tab line": the anatomy, the
   measured face, the order of the frame, and the departure note that a
   website's window is the page itself.
6. `site/README.md` — the frame table gains the tab-line row.

## Claims, falsifiers, mathc commands

- `the-site-tabs-and-the-window-tabs-sit-on-two-lines` — falsifier: a page
  tab inside `.tab-line`, or a window tab inside `.tab-bar`, and the check
  answers 1 with the file and the tab.
  `mathc add the-site-tabs-and-the-window-tabs-sit-on-two-lines "the tab bar holds the pages and the tab line holds the windows of the page" site "a tab of one line sits in the other line" fact --requirement "verifier:./scripts/dev check tests/checks/check-site-frame.el" --control "move one site tab into the tab line in the check copy"`
- `the-tab-line-wears-the-tab-line-face` — falsifier: a CSS variable of the
  tab line drifts from the measured face (grey85/black/0.9 height) and the
  check answers 1.
  `mathc add the-tab-line-wears-the-tab-line-face "the tab line is styled from the tab-line face measured in Emacs 30.2" site "the tab line CSS stops matching the measured face" fact --requirement "verifier:./scripts/dev check tests/checks/check-site-frame.el" --control "change the tab line background variable in the check copy"`

(The controls are edits the check run applies to its own copy of the tree —
the house pattern of the controls of `tests/checks/`.)

## Risks and invariants

- No JavaScript for navigation — both rows are links before any script.
- Theme persistence — both rows get light and dark values from the same
  palette table.
- No build step, no new dependency, no new request.
- The reading of a tab stays what `docs/SITE-DESIGN.md` decision 4 says: a
  tab is a window configuration — row 1 makes that reading *more* true.

## Step order

1. Measure and record (done — this file carries the numbers).
2. Markup split on the three pages.
3. CSS for the tab line; delete `.tab--sep`/`.tab--site`.
4. `script.js` split; verify `C-x b`, `+`, hover, mode line.
5. Checks delta; `docs/SITE-DESIGN.md` and `site/README.md`.
6. `./scripts/dev check tests/checks/check-site-*.el`, byte-compile, the
   changed-gate of `AGENTS.md`.

## Estimate and definition of done

4–8 hours. Done when: the frame reads menu bar → tab bar → tab line →
header line on all three pages with JavaScript off; the checks answer green
and their controls make them red; the design document names the tab line
with the measured face.
