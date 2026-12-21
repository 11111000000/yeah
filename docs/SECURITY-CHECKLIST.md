# SECURITY-CHECKLIST — one list, two phases

> Wave i200.  The same list serves the contributor before the PR and
> the receiver after the update.  A checklist item that cannot fail is
> a comment: every item must name what would make it red.

Walk it with your own agent.  The answer to every item is evidence
(file and line, command and verdict), never "looks fine".

## The wiring, not just the calls

- **Hooks and advice:** list every `add-hook`, `advice-add`, `fset` and
  timer the diff adds or moves.  A backdoor is rarely a call; it is a
  wiring.  Red if the list is incomplete.
- **Local variables:** a new file's mode line and directory-local
  variables stay inert when the harness opens the file.
- **Global state:** no new global keybindings, no `setq` of another
  feature's variables, no mutation of gptel.

## The surface

- **Network:** every URL the diff can reach, with a reason.  An
  unexplained URL is red.
- **Processes:** every `make-process` / `call-process`, its command
  and its stop.  A process without a stop is red.
- **Files:** every write outside the payload/session directory is red
  unless the wave names it.
- **Secrets:** no `auth-source` read without a reason tied to the
  task; no key, token or journal in output, examples or fixtures.

## The language

- **Evaluation:** `eval`, `funcall` on quoted symbols, `apply` on
  dynamic data — each is named or red.
- **Elisp traps:** the change passes `check-parens`, byte-compiles
  without warnings and walks `ELISP_BEST_PRACTICES.md` §11 for its
  subject.

## The method

- **Dependencies:** nothing new enters `lib/`; a new external tool
  enters only through the flake with a reason in `docs/ENGINEERING.md`.
- **The falsifier:** the wave's control bites — break the subject and
  the check turns red.  A control that cannot fail is a comment.

## The receiver's phase

After *Обновить*, the receiver's agent walks the same list over the
diff old→new before the new payload is trusted; the verdict lands in
the journal, and unknown is not pass.

## The list thins

The only permitted growth of this list is negative: an item that
becomes a deterministic check — a pattern, a hash, a gate — leaves the
human list and joins the machine.  The list must get shorter with
every incident, not longer; a checklist that only grows is a
bureaucracy being born.  When a wave automates an item, the wave's
note names the item it removed.
