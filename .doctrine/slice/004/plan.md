# Plan SL-004: real launchers register launches

`plan.toml` has the phases and their criteria. `commitment-ledger.toml` quotes each commitment of the design, and the four routed
findings of RV-026, beside the criteria that meet them. This file explains the order.

## Overview

```mermaid
flowchart LR
  subgraph postal
    P1["1 postal-run"] --> P2["2 postal-launch,<br/>shim (F-1)"]
    P2 --> P3["3 blanking,<br/>postal.zsh"]
    P3 --> P4["4 package,<br/>install guide"]
  end
  subgraph flakes["~/flakes"]
    P5["5 jail module,<br/>SPEC-003 (F-3)"]
    P6["6 host wiring (F-2)"]
  end
  P4 -- "push, with consent" --> P6
  P5 --> P7["7 install on host<br/>and in homes"]
  P6 --> P7
  P7 --> P8["8 VH 1-6 on the<br/>real broker (F-4)"]
```

An arrow means "needs". The order of work is the order in `plan.toml`, 1 to 8. Phase 5 needs nothing from postal (its tests use stub
`postal-launch` scripts), so it could run beside phases 1 to 4. It is placed after them because the two repositories have different
test runs and commit rules, and one at a time is simpler.

## Why this order

- **The runner first (1).** `postal-run` is small and needs only a fake `postal-launch`. Phase 2 then has a tested runner to start
  sessions through. RV-026 F-1 asks for exactly that: its criterion runs an ordinary session through the runner and the real shim, so
  its host is the first phase where both exist.
- **The program is one phase (2), in two commits.** The pure move of `tests/launcher.ts`, with its references and config includes
  updated, is green alone and commits first, so `git log --follow` keeps the history. Dropping the exec and pointing `launcherCommand`
  at the runner must land together: the existing session tests start harnesses through the stub's exec until the runner replaces it.
  Three existing cases change expectation, as the outcome table requires (a variance on C-43).
- **Blanking and the zsh file next (3).** They depend on nothing in phase 2, but extend the lint configuration and `lint-sh` that phases 1
  and 2 create.
- **The package last in postal (4).** It installs files from phases 2 and 3, and its install check runs the real program.
- **The push sits between postal and the `~/flakes` root (inq-3).** The root input needs a pushed commit with the package, and the pi pin
  of phase 7 needs one with the extension. The design pushed "when the slice lands"; the user's brief put it before the input phase. The
  commitment ledger records this as a realisation variance on C-29. Consent is asked when phase 6 starts.
- **Install, then verify (7, 8).** Phase 7 changes the user's machine and harness homes, so it waits for both `~/flakes` phases and asks
  first. The pi homes are shared with other work, so the pins are
  not written in phase 7. Phase 8 writes each pin with the user's other pi use paused and starts pi at once: that start is the first
  after the pin, and witnesses both the uncached install from GitHub and VH 3's blanking (RV-027 F-1, F-14; RV-028 F-6). One fresh jail home witnesses the install from nothing (RV-027 F-9). Phase 8 is RV-026 F-4's host: VH 1-6 on a real broker, with both negative
  controls, through both the unjailed and the jailed path.

## Choices made here, within the design

- **The pi install assumption is closed at planning, not in a phase.** pi 1.10.0 runs `npm install --omit=dev` in a git package's clone,
  and postal has only devDependencies, so the install adds nothing (EVD-033, inspection plus a local run). What remains unobserved is the
  real pin from GitHub; phase 8 observes it on the first start in each pi home.
- **`~/flakes` phases have no VT rows.** `verify-vt` reads paths in postal. Their checks are `nix build` of `checks.*` and `just test`,
  recorded as VA rows with the exact commands.
- **Each routed control is run once against its wrong candidate** and recorded in the phase sheet: a symlinked test `postal-launch` for
  F-1, a system-only overlay guard for F-2, makers without the default and an unreachable call for F-3, and the two VH candidates for
  F-4. A check that cannot fail is not counted.
- **Host evaluation checks join `hosts.nix` `factoryChecks`** (`checks.factories`, phase 6), which `just test` already builds and which
  already evaluates every home, so F-2's darwin assertion keeps running after the slice.
- **`~/flakes` and `~/.config/zsh` live in the `$HOME` repository**, which has the user's own uncommitted files. Every commit there names
  its paths. `~/flakes/flake.lock` held the user's uncommitted `orrery` bump on 2026-12-18, so phase 6 waits for the user to settle it
  (EN-3). `just home-switch` and the hand edits of harness homes wait for the user's go-ahead (PHASE-07/EN-2). Home files are edited,
  never committed by the slice.

## Plan review

RV-027 (commitments, Codex) and RV-028 (sequencing) reviewed the first draft. Every finding is answered `fix-now`. Later rounds' findings are
answered in later revisions. PHASE-07's EX-4 and VA-2 were dropped then; those ids are retired and never reused (RV-027 F-13).
The four routed-finding rows C-50 to C-53 are retired for an extraction slip and replaced by C-55 to C-58 (RV-027 F-2).

## Risks

| Risk | Where it is met |
|---|---|
| The gate outgrows 30 s (POL-001); 18 s before this slice | Each postal phase ends with `just gate` within budget. The new tests start Node and sh only. |
| A worker in a jail lacks `shellcheck` until the dev-env reloads | Phase 1, EX-3: reload the dev-env after adding it |
| Nix sees only tracked files, so a new file is missing from the package | Phase 4, EX-2: build with the files `git add`ed |
| The pushed postal commit lacks a later fix | The pin and the lock name commits; a later fix is one more push and `nix flake update postal`, with consent |
| Hand-merged homes drift (DEC-015) | Phase 7 diffs each file against its backup; VH 3 and 6 |
| A home switch or jail rebuild breaks the user's working setup | Phase 7 asks first; home-manager keeps the previous generation |
