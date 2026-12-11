# Wave 3 — the reliability of the site

> Scope: `tests/checks/`, `site/`, `docs/SITE-DESIGN.md`,
> `docs/STATUS.md`, `spec.json`.
> Builds on waves 1 and 2: it checks the frame they built and closes the
> sharing gaps. The heart of the wave is the checks, not the files.

## Goal

The site leaves the state of "green by eye" and enters the state of the
repository: every structural promise of the site is a claim with a
verifier and a control, the two secondary pages share a social card, a
sitemap names the three pages to the machines, and the documents describe
the site as it is — three pages, not "three files".

## Checks and falsifiers

All checks are pure Elisp canaries in `tests/checks/`, run by
`./scripts/dev check tests/checks/…`, wired into the specification with
`mathc add` (commands below). None of them touches the network, none of
them needs a browser; each parses the HTML of the three pages the way
`check-every-diagram-points-at-files-that-exist.el` parses the pictures.
A check that cannot fail is a comment, and every check below has a
control that breaks it by one edit.

1. **`check-site-links.el`** — every internal `href` of the three pages
   resolves: an `#anchor` names an `id` in the same file, a relative path
   names a file that exists (including `../` from the secondary pages).
   *Falsifier:* delete the `id` of any linked anchor — the check goes red
   with the file and the href that dangles.
2. **`check-site-frame.el`** (the wave 1 check, kept here as the
   contract) — the same three site tabs on every page, the Buffers menu
   lists the site buffers and every `data-buffer` window of its page, no
   File menu links to another page, one `button--primary` in the hero.
   *Falsifier:* remove one site tab from one page.
3. **`check-site-nojs.el`** (the wave 2 check) — every `.menu` is a
   `<details>`, every `.tab` is an `<a>` with an `href`.
   *Falsifier:* turn one tab back into a `<button>`.
4. **`check-site-windows.el`** — every element carrying `data-buffer` is
   a `section` inside `.buffer__content` and appears in the Buffers menu
   of its page. *Falsifier:* the `*paper*` case — an `<article>` the
   frame cannot see.
5. **`check-site-sharing.el`** — every page carries `og:title`,
   `og:description`, `og:type`, `og:url` and `og:image`, and the image is
   an absolute URL with a version query (the social-cache rule of
   `site/README.md`). *Falsifier:* a page without `og:image`.
6. **`check-site-one-address.el`** — the set of distinct hrefs behind the
   benchmark label over all pages is exactly `{#bench}`; the same audit
   runs for the journal and the comparison (one destination each, the
   page itself). *Falsifier:* point the footer `Benchmark` at GitHub.

## File-by-file changes

- **`site/sitemap.xml`** (new) — the three pages, absolute URLs under
  `https://11111000000.github.io/yeah/` (`/`, `/journal/`,
  `/comparisons/`), `lastmod` set to the date the page was last touched;
  the date is written by hand at the wave (the site has no build step and
  will not grow one for a sitemap).
- **`site/journal/index.html`, `site/comparisons/index.html`** — the og
  block gains `og:image` with the absolute URL of `assets/og.png` and the
  same `?v=2` query the main page uses. One card for all pages today;
  per-page cards are an owner decision parked in wave 4, and the shared
  card is the honest minimum: the name of the site on every link.
- **`docs/SITE-DESIGN.md`** — line 13 says "three files"; the site is
  three pages (`index.html`, `journal/index.html`,
  `comparisons/index.html`), two stylesheets-worth of shared `styles.css`,
  one `script.js` and assets. The sentence is corrected, and the
  departures of waves 1 and 2 are named where the design names
  departures.
- **`site/README.md`** — the same correction, plus the sitemap in the
  asset list and a line that says: the deploy publishes `site/` on push
  to `main` touching `site/**` — a docs-only commit does not deploy.
- **`docs/STATUS.md`** — one new row: the site checks, with the command
  and the date, in the house format of the file (a number without a
  command and a date is a memory).

## mathc commands

```sh
mathc add site-links-resolve \
  "every internal link of the site resolves" \
  "site" \
  "one dangling anchor or missing file" \
  fact \
  --requirement "verifier:./scripts/dev check tests/checks/check-site-links.el" \
  --control "remove the id of a linked anchor"

mathc add site-sharing-cards \
  "every page carries a social card with an absolute versioned image" \
  "site" \
  "a page missing og:image or carrying a relative image URL" \
  fact \
  --requirement "verifier:./scripts/dev check tests/checks/check-site-sharing.el" \
  --control "remove og:image from the comparison page"

mathc add site-entities-have-one-address \
  "each named entity of the site has exactly one destination" \
  "site" \
  "two different hrefs behind one entity label" \
  fact \
  --requirement "verifier:./scripts/dev check tests/checks/check-site-one-address.el" \
  --control "point the footer Benchmark at GitHub"
```

(The frame, no-JS and window checks are added by waves 1 and 2; this wave
adds the links, sharing and one-address claims, and runs the whole set
together for the first time.)

## Risks and invariants

- The checks read the HTML as text; they do not fetch and do not render.
  A link that resolves syntactically can still be semantically wrong —
  the check says so in its own output, and the controls are the answer.
- Unknown is not pass: a check that cannot parse a page exits 3, not 0.
- The deploy is not a check: GitHub Pages publishes whatever is in
  `site/`; the checks live in the repository and gate the merge, the
  deploy only ships. A docs-only commit does not deploy (the workflow
  triggers on `site/**` and the workflow file).
- No build step is introduced: the sitemap and the og tags are static
  files, written by hand, dated by hand.

## Step order

1. `check-site-links.el` (the most general; it will bite first).
2. The og blocks and `sitemap.xml`.
3. `check-site-sharing.el`, `check-site-one-address.el`.
4. The documentation corrections (`SITE-DESIGN`, `site/README`,
   `docs/STATUS.md`).
5. `mathc add` for the three claims.
6. The whole set of site checks, then `./scripts/dev gate-fast` +
   `./scripts/dev map`, then the merge ritual.

## Estimate

4–6 hours.

## Definition of done

- Six site checks (frame, no-JS, windows from waves 1–2; links, sharing,
  one-address from this wave) are green on the wave tree.
- Each check has bitten: the control of each claim was applied once, the
  check went red, the control was reverted.
- `sitemap.xml` lists the three pages; the two secondary pages answer a
  shared social card.
- `docs/SITE-DESIGN.md` and `site/README.md` describe the site as it is.
