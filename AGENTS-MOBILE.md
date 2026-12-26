# AGENTS-MOBILE.md — the mobile road every agent must read

> Yeah has a second repository.  `/home/az/Projects/yeah` is the
> kernel; `/home/az/Projects/yeah-mobile` (GitHub
> [11111000000/yeah-mobile](https://github.com/11111000000/yeah-mobile))
> is the Android distribution of Emacs 31.1 that carries the agent on
> the phone.  Every change that can touch the phone lands in the
> right repository BEFORE it merges.  This file says which one; the
> routing map of the two repositories is
> `docs/DECENTRALIZED-DEVELOPMENT.md` §2.

## The one routing rule

| The change touches | Edit in | The record |
|---|---|---|
| a kernel `lib/yeah-*.el` that is neither a fork nor mobile-only | `yeah` | wave in the parent |
| a mobile fork (the list below) | `yeah-mobile` | claim in `spec.json` there |
| a mobile-only file (the list below) | `yeah-mobile` | claim in `spec.json` there |
| the APK, the build, the splash, the wizard, the branding | `yeah-mobile` | claim + the release ritual |

- Kernel fixes reach the phone only through the sync: after the
  parent `main` carries the fix, run `./scripts/sync-kernel.sh` in
  yeah-mobile; the projection claim
  (`the-payload-kernel-is-a-projection`) holds the rule, and a
  hand-edited payload copy of a non-fork kernel file fails
  `./scripts/sync-kernel.sh --check`.
- A fix merged in the parent is not on the phone yet: yeah-mobile
  must sync, build and release, and the phone updates over the air
  from the GitHub release.  The ritual is
  `yeah-mobile/AGENTS.md`, «The release of a build».

## The lists

The source of truth is `yeah-mobile/scripts/sync-kernel.sh`; the
state below is as of 2026-12-26.

Mobile forks — the payload copy owns its Android drift, edit it in
yeah-mobile only: `yeah-compose.el`, `yeah-doctor-ui.el`,
`yeah-journal.el`, `yeah-product.el`, `yeah-session-list.el`,
`yeah-sidebar.el`.

Mobile-only files — they exist only in yeah-mobile: `yeah-look.el`,
`yeah-settings.el`, `yeah-splash.el`, `yeah-touch.el`,
`yeah-update.el`.

Everything else under `payload/yeah-mobile/yeah/` is the parent's
`lib/` projected byte for byte at the SHA in `KERNEL.sha`.

## Where the phone surfaces live

- The header strip and every header-line button (Отправить, Закрыть,
  Стоп, Назад…), the edge history gesture and the close buttons:
  `yeah-touch.el` (mobile-only).
- The composer and sidebar header layouts: the forks
  `yeah-compose.el` and `yeah-sidebar.el`.
- The splash, the settings wizard, the update/OTA road and the theme:
  the mobile-only files of the same names.

A tap reaches this port on more than one road: the finger arrives as
a synthesized `mouse-1`, the stylus as a real `mouse-3` (the walk of
2026-12-21), and a press that slides arrives as a `drag-mouse-*`.  A
button that binds only the clean clicks is a button the pen cannot
press: every pressed thing binds the guarded drag road as well.

## Read also

- `docs/MOBILE-CONTRIBUTION-ARCHITECTURE.md` — «у себя», «в ядро»,
  «к себе», and the borders of trust.
- `docs/MOBILE-DEVELOPMENT-GUIDE.md` — the practical steps.
- `yeah-mobile/AGENTS.md` — the rules of that repository itself.
