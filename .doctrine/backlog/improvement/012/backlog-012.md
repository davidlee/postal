# IMP-012: The launcher takes the project's name from the shared project registry when it declares one

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

## Context

Orrery ISS-081: one repository had three project names, from orrery's
registry, from zmux and from this launcher. The registry is the authority.
Orrery ships `orrery-project-for [--field NAME] [PATH]`, which prints the
declared project that holds PATH and exits 0, or prints nothing and exits 1.
It reads a linked git worktree or a secondary jj workspace back to the main
checkout. zmux's `zmx-new` already asks it (zmux IMP-020). The user ruled on
2026-12-25 that the three programs use the registry's `name`, and that this
change needs a backlog item and a sketch, not a slice.

## Sketch

```
  projectAndWorktree
    ├─ worktree: git, else jj, else the current directory   (unchanged)
    └─ project:  orrery-project-for --field name CWD  ── a name ──▶ that
                    absent, fails, or no name: the base name, as now
```

- One function in `launcher/postal-launch.ts`. The broker, the validators,
  the registration format and the database do not change.
- The program is optional and found on PATH. Absent, a non-zero exit, a
  failure to run, or an answer that is not one line of `[a-z0-9_-]` gives
  today's derivation. A name of that form always passes the registration
  rule (at most 200 characters, no control character).
- The launcher still ignores zmx's `project` label (SL-003 design), and the
  latest registration still sets the project (DEC-005).

## What this does not do

- **RSK-002 stays open.** A directory the registry does not declare still
  gets its base name, which can equal a declared project's name, so two
  repositories can still share a scope. The fix RSK-002 names, an authority
  key apart from the label, is not part of this item.
- **A mixed period.** A running agent keeps its project until its harness
  starts again. Where a declared name differs from the directory's base
  name, agents of one repository under the two strings cannot list each
  other or open a rally until the old ones restart. Mail is addressed by
  launch id and is not affected.

## Built (2026-12-25)

- `launcher/postal-launch.ts`: `declaredProject`, asked in
  `projectAndWorktree`; the git and jj derivation is unchanged, as
  `derivedProjectAndWorktree`, and still runs first, so its errors are as
  they were.
- `tests/launcher.test.ts`: one test, with a stub program on the test host's
  PATH. It failed before the change (project `postal` where `declared` was
  wanted) and passes after. It covers the main checkout, a linked worktree,
  a directory outside git, the arguments passed, exit 1, five answers that
  are not a name, and a program that kills itself.
- `just gate` passed in 28 s, within its budget.

Not done:

- No run against the real `orrery-project-for`: it is not on PATH here yet.
  zmux was tried against the built program; the arguments are the same.
- No user document describes how the project is chosen, so none was
  changed. `docs/install.md` could say that the program is optional.
- A program that hangs costs the launcher's limit (5 s by default) before
  the fallback. Not tested.
