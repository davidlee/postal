# Implementation Plan SL-001: Harness wake spikes

Prose companion to `plan.toml`. Narrative only — no queried data lives here
(the storage rule); the phase list, criteria, verification, and links are
authored in the TOML. Use this for the plan's rationale and sequencing.
<!-- Reference forms: `lib:reference/glossary.md` § reference forms. -->

## Overview

Two phases: build the probe kit, then run the trials. The code is throwaway and the design already
gives the files, the runs and the pass criteria. The user chose this light shape over a
phase-by-phase plan, so there is no commitment ledger, no formal plan review and no worker dispatch.

## Sequencing & Rationale

**Build everything first.** The trials need the user at the keyboard. Finishing the kit first keeps
their time for trials, not for waiting on code.

**Trial order: pi, Codex, Claude.**

- pi needs no new login and has the best-documented wake path. A failure there most likely points to
  the broker or the jail mount, so it tests our own parts first.
- Doing pi first also lets the temporary flake mount be reverted early. While it is in place, no
  postal jail starts without `POSTAL_PROBE_SOCKDIR`.
- Codex comes next, with one login and source-backed predictions to compare against.
- Claude is last. It has the most variants and an undocumented inbox format.

**Fixing stubs during trials is expected.** Fix them in place. Stop and ask the user only if a fix
changes what a trial proves.

## Notes

- dev-envs builds the jails from tracked files, including uncommitted edits to them. After the
  `flake.nix` edit, reload the dev shell so `jpi` is rebuilt with the mount.
- Unverified: that `jpi` passes `POSTAL_PROBE_SOCKDIR` through `zmx-new` to the jail launcher. Check
  it before the first pi trial.
