# Notes SL-008: Rallies: a broker-owned turn between two agents, with an optional referee

Durable per-slice scratchpad — tracked in git. The place to lift anything from a
disposable phase sheet (`.doctrine/state/.../phase-NN.md`) that must survive
`rm -rf` before the slice close-out audit harvests it.

## Harvest
<!-- single-copy: updated in place each harvest; ids only, never restated content -->
fresh-as-of: 2026-12-22 · design (no run started) · after c1d774c

### Produced
- scope (c1d774c); research artefact `research/research.md` + `raw/` (gitignored), incl. stop-hook addendum
- backlog: ISS-005, IDE-001, IDE-002, RSK-004; RSK-001 amended; doctrine IMP-538 (a267bbb59)

### Learned
- broker sees turn start only; wakes exist only per delivery (research.md Thread 2)
- all three harnesses can refuse a stop and continue (research.md addendum); CON-001 still forbids relying on it alone
- RV-037 records the wrong responder (ISS-004)

### Open
- human decisions 2026-12-22, in scope prose only (no DEC yet): any agent may open; limit 20 round trips; referee = config command chosen by name; jail downwards only; SL-007 needed first — design to mint DECs
- defaults awaiting design: referee runs in opener's worktree; `POSTAL_REFEREE_<NAME>` env registry; cap unchanged
- design questions: research.md § Design-input deltas, addendum Open list, RSK-004 context threshold
