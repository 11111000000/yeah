# Wave 2 — the pages return to the File menu

> Scope: `site/index.html`, `site/journal/index.html`,
> `site/comparisons/index.html`, `tests/checks/check-site-frame.el`.
> Blocked by nothing; it does not depend on wave 1, and wave 1 does not
> depend on it. The owner named both doors on 2026-12-11.

## Goal

The owner: «все страницы допустим в меню File пусть будут… они из главной
страницы должны открываться». The waves of v0.12.0 removed
`Open Journal…` and `Open Comparison…` from the File menu and left the pages
reachable only through the tab strip and the Buffers menu. This wave puts
the pages back behind `Open …`, where an Emacs reader expects a thing to be
opened, and fixes the small defects the removal left behind.

## The two options the owner named

- **Option A — implemented by this wave.** The File menu carries the pages,
  in the wording of `Open …`: opening a page is finding a file, which is
  what the menu says. The stock menu bar of Emacs 30.2 stays untouched —
  six menus, no additions.
- **Option B — documented, not implemented.** A dedicated menu (a `Yeah`
  menu beside `File`/`Edit`, the way a package adds its own menu). It is
  also Emacs-authentic, but it adds a seventh menu to a bar the design
  document measured as the stock one, and it duplicates the doors that row 1
  of the tabs (wave 1) and the Buffers menu already give. If the owner
  prefers B, this wave becomes B in one sitting; the checks below are the
  same shape.

## File-by-file changes

1. `site/index.html` — the File menu becomes:
   `Open Journal…` → `journal/`; `Open Comparison…` → `comparisons/`;
   separator; `Install package…` (as today); separator; `Open File (README)`,
   `Open File (LICENSE)`, `Open File (spec.json)`; `Open Directory
   (repository)` — all as today.
2. `site/journal/index.html` — the File menu becomes: `Open Site…` → `../`;
   `Open Comparison…` → `../comparisons/`; separator; `Open File (README)`;
   `Open Directory (repository)`. The stray leading separator of the current
   menu (line 52) disappears with the rewrite.
3. `site/comparisons/index.html` — the File menu becomes: `Open Site…` →
   `../`; `Open Journal…` → `../journal/`; separator; `Open File
   (comparison)` → the source document on GitHub; `Open Directory
   (repository)`.
4. `tests/checks/check-site-frame.el` — the File-menu contract: the File
   menu of every page names every other page (and `Open Site…` on the
   secondary pages); a page missing from a sibling File menu turns the check
   red.

Together with wave 1 the pages are openable from the main page three ways —
row 1 of the tabs, the Buffers menu, the File menu — and from each page two
ways. The owner's «должны открываться» is satisfied by construction.

## Claims, falsifier, mathc command

- `the-file-menu-carries-the-pages` — falsifier: delete an `Open …` page
  item from any File menu in the check copy — the check answers 1 with the
  page and the missing link.
  `mathc add the-file-menu-carries-the-pages "the File menu of every page names the other pages of the site" site "a File menu stops naming a sibling page" fact --requirement "verifier:./scripts/dev check tests/checks/check-site-frame.el" --control "remove the Open Comparison item from the File menu of the main page in the check copy"`

## Risks and invariants

- The wording stays `Open …` with the ellipsis — the voice of the menu bar.
- No JavaScript involved; the items are plain links.
- The stock shape of the menu bar is untouched (option B would touch it —
  that is exactly why it is documented instead).

## Step order

1. The three File menus.
2. The check contract.
3. `./scripts/dev check tests/checks/check-site-frame.el`; the changed gate.

## Estimate and definition of done

1–2 hours. Done when: every File menu names every sibling page; the check
holds and bites; the journal menu no longer begins with a separator.
