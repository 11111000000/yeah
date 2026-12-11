# Wave 3 — the measured fidelity audit, and the checks that stop the drift

> Scope: `site/styles.css` (fixes only where the audit says so),
> `tests/checks/`, `docs/SITE-DESIGN.md`, `site/README.md`.
> Runs after waves 1 and 2: it audits the frame they leave behind.

## Goal

The owner: «раньше это меню больше было похоже на Emacs». A verdict like
that is not answered by taste; it is answered by a table. This wave measures
every part of the frame against Emacs 30.2 the way `docs/SITE-DESIGN.md` did
when the frame was first drawn, records where the site drifted, repairs the
drift, and pins the repaired values with checks — so the next "small
improvement" cannot quietly move a face again.

## The audit table

Every row: element / the value in Emacs 30.2 (how it was measured) / the
site today / verdict / fix. The measurement tools are the ones the design
document already used: the installed Emacs
(`/nix/store/bgfi11nshqcyrc6ppyrr6b4dq61a31wk-emacs-30.2`) for the face
specs, and pixel-sampled screenshots of the real frame for the parts the
window system draws. The table lands as an appendix of
`docs/SITE-DESIGN.md`; the rows below are the plan, the wave fills the
current values from `site/styles.css` and repairs where the verdict says so.

| Element | Emacs 30.2 (measured) | Suspect in the site | Fix |
|---|---|---|---|
| tab bar | `tab-bar`: variable-pitch, grey85/black | today: grey85, mono 0.76rem — the face inherits variable-pitch; the site forces mono | decide: keep mono as a named departure, or restore variable-pitch |
| tab line (wave 1) | `tab-line`: variable-pitch, height 0.9, grey85/black | new element | style from the measurement wave 1 recorded |
| selected tab | `tab-bar-tab`: box released-button on the bar | released-button box exists | keep; verify both rows |
| inactive tab | `tab-bar-tab-inactive`: grey75 | today: transparent on the bar | grey75 background per face |
| menu bar | window-system styled; sampled `#f6f5f4` | `<details>` refactor: `.menu[open]` replaced `.menu.is-open`, the marker is hidden, a `:focus-visible` ring was added | audit the four states (idle, hover, open, keyboard) against the sampled look; keep the ring for keyboard only |
| header line | grey90/grey20 | unchanged since the design | verify only |
| mode line | grey75/black, released-button box, inactive grey90 | unchanged | verify only |
| echo area | the minibuffer window; cursor at point | unchanged | verify only |
| fringe | grey95 | unchanged | verify only |
| faces of syntax | font-lock set of the design | unchanged | verify only |

The suspects the diff of v0.12.0 names, verified statically in
`site/styles.css` today: `.tab--site` is only `font-weight: 600` (nothing
structural — wave 1 removes the class with the strip); `.menu[open]`
replaced `.menu.is-open`; `::-webkit-details-marker` is hidden; a
`.menu__title:focus-visible` ring was added. Each gets a verdict row; the
ring stays (keyboard focus must remain visible — the accessibility rule of
the design document), the rest is measured, not assumed.

## Checks delta

The checks of v0.12.0 stay. This wave adds one and tightens two:

- **`check-site-faces.el`** (new) — the CSS variables of the frame
  (`--face-tab-bar-*`, the tab-line variables of wave 1, `--face-mode-line-*`,
  `--face-header-line-*`, the menu colours) equal the measured table. A
  variable that drifts from the measurement answers 1 with the variable and
  the two values. Control: change one variable in the check copy.
  `mathc add the-site-faces-match-the-measurement "the frame CSS variables equal the faces measured in Emacs 30.2" site "a frame variable drifts from the measured value" fact --requirement "verifier:./scripts/dev check tests/checks/check-site-faces.el" --control "change --face-tab-bar-bg in the check copy"`
- **`check-site-frame.el`** (tightened by waves 1–2) — the two-row anatomy
  and the File-menu contract; this wave only makes sure their claims are in
  the specification (50 claims are active today; the new ones join with
  `mathc add`, or start `mathc dormant` if the owner wants the map small).
- **`check-site-windows.el`** (tightened by wave 1) — row 2 names every
  `data-buffer` window of its page.

No check touches the network; no check needs a browser. A check that cannot
fail is a comment; unknown is not pass.

## Documentation

- `docs/SITE-DESIGN.md` — the audit table as an appendix; the tab-line
  section (wave 1); every departure named where the document names
  departures.
- `site/README.md` — the frame table gains the tab line; the preview note
  mentions two lines of tabs.

## Risks and invariants

- The audit may convict the design itself (for example, mono chrome where
  Emacs uses variable-pitch). The rule of the repository applies: name the
  departure in the design document, or repair the site — never leave the
  table lying.
- No build step, no new dependency; checks stay pure Elisp over the HTML.

## Step order

1. Measure and fill the table.
2. Repair the rows the table convicts.
3. `check-site-faces.el`; tighten the two contracts.
4. Docs; `./scripts/dev check tests/checks/check-site-*.el`; the changed
   gate; the map for the record.

## Estimate and definition of done

4–6 hours. Done when: the table is in the design document with measured
values and verdicts; every convicted row is repaired or named as a
departure; the faces check holds and its control makes it red.
