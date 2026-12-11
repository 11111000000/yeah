# Wave 2 — the honesty of the frame

> Scope: `site/*.html`, `site/script.js`, `site/styles.css`,
> `docs/SITE-DESIGN.md`, `site/README.md`.
> Builds on wave 1: it assumes a Buffers menu on every page and the site
> tab bar. Repairs the frame where it lies or goes silent.

## Goal

Every part of the Emacs frame either behaves the way it looks or is named
as a departure in the design document. After this wave the site navigates
without JavaScript, the journal's paper is a window the frame can see,
Back and Forward step through buffers, the Help menu stops mislabeling
its targets, and `C-x C-f` stops running a search.

## Model — a decision per defect

1. **Menus become native disclosure.** Each `.menu` turns into
   `<details class="menu" data-menu="…"><summary
   class="menu__title">…</summary><ul class="menu__list">…</ul></details>`.
   Without JavaScript the menu opens and closes natively; with JavaScript,
   `site/script.js` keeps the Emacs behaviour on top: hover-to-switch when
   a menu is open, Escape to close, arrow keys over the items. The list
   keeps its fixed-position styling (`position: fixed`, the
   `placeMenu` logic), so the drawn frame does not change; the disclosure
   marker of the summary is hidden (`summary { list-style: none }` and the
   WebKit pseudo-element), so the menu bar still reads as Emacs 30.2.
2. **Tabs become real links.** `<button class="tab">` becomes
   `<a class="tab" href="#window">` (the site tabs of wave 1 are links
   already). Without JavaScript the anchor jumps; with JavaScript `goTo`
   still intercepts the click for the chrome offset, the smooth scroll and
   the history entry. `role="tab"` and `aria-selected` stay — a link can
   carry them honestly. The sections get `scroll-margin-top` equal to the
   pinned chrome, so the no-JS jump lands under the bars, not beneath
   them.
3. **The paper becomes a section.** `site/journal/index.html:155`
   `<article id="paper-1" data-buffer="*paper*">` becomes
   `<section>`; the selector of `site/script.js:195`
   (`.buffer__content section[data-buffer]`) then sees it. The journal
   page gains a `*paper*` window tab after the separator (the paper is a
   window of the page, the reading of wave 1), and `C-x b` completes over
   it. The `article` element is not kept: one honest list of windows
   beats a semantic nicety the frame cannot see.
4. **`+` works everywhere.** Wave 1 puts a Buffers menu on every page, so
   `openBuffersMenu` (site/script.js:184) finds one. The button stays and
   stops being a silent no-op on the secondary pages.
5. **Back and Forward step through buffers.** `goTo` switches
   `history.replaceState` for `pushState`, and the page listens to
   `hashchange` and `popstate`: the target scrolls, the mode line follows,
   the selected tab follows. In Emacs there is no Back; on the web there
   is, and a visitor who presses it should stay inside the frame. The
   departure is named in `docs/SITE-DESIGN.md` § the decisions, next to
   the other named departures.
6. **The Help menu tells the truth.** Three items, three decisions:
   - `Emacs Tutorial` → rename to `Yeah Tutorial` (the target `#keys`
     stays — it is the tutorial of this frame, not of Emacs).
   - `Find Emacs Packages` → target becomes `https://elpa.gnu.org/` (the
     label is true again; the repository already lives in the File menu).
   - `About Emacs` → rename to `About Yeah` (the target `#about` stays).
   The menu keeps the shape of the Emacs 30.2 Help menu; only the lies
   leave.
7. **`C-x C-f` opens the File menu.** `COMMANDS["find-file"]` calls a new
   `openFileMenu()` (the same shape as `openBuffersMenu`) instead of
   `openSearch`. The File menu is what find-file opens here — it holds
   the files of the repository. The `*keybindings*` window and the keys
   list in `site/README.md` are updated to say so; the old text admitted
   the lie, the new text has no lie to admit.

## File-by-file changes

- `site/index.html` — menus to `details/summary`; tabs to links; Help
  labels; the `*keybindings*` text for `C-x C-f`.
- `site/journal/index.html` — the same menu/tab change; the paper
  `<article>` → `<section>`; the `*paper*` tab after the separator.
- `site/comparisons/index.html` — the same menu/tab change.
- `site/script.js` — menu bindings move from the title button to the
  `summary`/`details` pair (toggle `open`, keep placement, hover, Escape,
  arrows); tab clicks come from anchors; `pushState` + `hashchange` +
  `popstate`; `openFileMenu`; `find-file` command retargeted.
- `site/styles.css` — summary reset (no marker, same face), focus ring
  preserved, `scroll-margin-top` for `section[data-buffer]`.
- `docs/SITE-DESIGN.md` — the two new departures (Back/Forward;
  find-file opens the File menu) and the menu implementation note.
- `site/README.md` — the keys list: `C-x C-f — find file: opens the File
  menu of the frame`.

## New claims and falsifiers

```sh
mathc add site-navigation-without-javascript \
  "every menu is a native disclosure and every tab a real link" \
  "site" \
  "a menu that is not a details element or a tab without an href" \
  fact \
  --requirement "verifier:./scripts/dev check tests/checks/check-site-nojs.el" \
  --control "turn one tab back into a button without href"

mathc add frame-sees-every-window \
  "every element with data-buffer is a window the frame tracks" \
  "site" \
  "a data-buffer element outside the windows of its page" \
  fact \
  --requirement "verifier:./scripts/dev check tests/checks/check-site-windows.el" \
  --control "rename the paper section back to article"

mathc add back-and-forward-step-buffers \
  "buffer switches leave history entries and popstate scrolls the frame" \
  "site" \
  "goTo still calls replaceState or no popstate handler exists" \
  fact \
  --requirement "verifier:./scripts/dev check tests/checks/check-site-history.el" \
  --control "revert goTo to replaceState"

mathc add help-labels-match-targets \
  "every Help item leads where its label says" \
  "site" \
  "a Help label whose target contradicts the label" \
  fact \
  --requirement "verifier:./scripts/dev check tests/checks/check-site-help.el" \
  --control "rename Yeah Tutorial back to Emacs Tutorial"

mathc add find-file-opens-the-file-menu \
  "the find-file command opens the File menu" \
  "site" \
  "find-file still bound to openSearch" \
  fact \
  --requirement "verifier:./scripts/dev check tests/checks/check-site-help.el" \
  --control "point find-file at openSearch again"
```

## Checks

`tests/checks/check-site-nojs.el`, `check-site-windows.el`,
`check-site-history.el`, `check-site-help.el` — pure Elisp over the HTML
and the script: every `.menu` is a `details`, every `.tab` has an `href`;
every `data-buffer` element is a `section` inside `.buffer__content`;
`script.js` contains `pushState` and a `popstate` listener and no
`replaceState`; the Help menu pairs each label with the target the plan
names; `find-file` calls `openFileMenu`. Each check fails on the control
named above — a check that cannot fail is a comment.

## Risks and invariants

- `<details>` must not redraw the menu bar: the summary reset and the
  fixed list are the whole risk; the light theme, the dark theme and the
  focus ring are the acceptance.
- Native disclosure and the JS layer must not double-toggle: the script
  toggles `open`, it does not call `click()` on the summary.
- `pushState` on every window tab adds history entries — that is the
  point; `hashchange` from a manual hash edit must not fight `popstate`.
- No runtime dependency, no build step, theme persistence untouched.
- The Emacs look survives: the cursor, the echo area, the mode line and
  the keys of `docs/SITE-DESIGN.md` are not touched by this wave.

## Step order

1. Menus → `details/summary` on the three pages; styles.
2. Tabs → links; `scroll-margin-top`; script adaptation.
3. The paper → section; the `*paper*` tab.
4. `pushState`/`popstate`/`hashchange`.
5. Help labels; `find-file` → `openFileMenu`; the texts.
6. The four checks; `mathc add`.
7. `docs/SITE-DESIGN.md` and `site/README.md`.
8. `./scripts/dev gate-fast` + `./scripts/dev map`, then the merge ritual.

## Estimate

6–8 hours.

## Definition of done

- With JavaScript disabled: every menu opens, every tab navigates, the
  paper is reachable by anchor.
- With JavaScript enabled: hover, arrows, Escape and the smooth scroll
  behave as before; Back and Forward walk the buffers.
- `*paper*` is a tab, is tracked by the mode line, and `C-x b` completes
  over it.
- The Help menu has no mislabeled item; `C-x C-f` opens the File menu.
- Every check is green and has bitten under its control.
