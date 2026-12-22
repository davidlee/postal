# Notes SL-008: Rallies: a broker-owned turn between two agents, with an optional referee

Durable per-slice scratchpad — tracked in git. The place to lift anything from a
disposable phase sheet (`.doctrine/state/.../phase-NN.md`) that must survive
`rm -rf` before the slice close-out audit harvests it.

## Design triage (2026-12-22, run dr-01a29b57)

Map: `doctrine design tree SL-008` (inq-1..inq-24). Summary only; the map is the record.

- **Shaping decisions (human, 2026-12-22), to become DECs:** any agent opens (inq-2); 20 round trips, opener may lower (inq-3);
  referee = config command by name (inq-13); jail downwards only (inq-11); SL-007 first (inq-7).
- **Defaults to confirm:** referee in opener's worktree (inq-15); `POSTAL_REFEREE_<NAME>` env registry (inq-14); cap as today (inq-10).
- **Design questions:** two-step open, as ADR-001 forbids waiting on the referee in a request (inq-4); rally membership of mail (inq-5);
  close and human stop (inq-6); turn-notice wake + DEC-028 carve-out (inq-9); referee as effect then fact (inq-16); failures (inq-17);
  doctrine adapter under ADR-002 (inq-18); backstop nudge under CON-001 (inq-22); surface (inq-24).
- **Spike candidates:** continuation turn ID and cap reset (inq-20); stop-guard speed and stale turn (inq-21); RSK-004 context threshold (inq-23).
- **Risks:** RSK-001 (widened by repeated wakes; bounded by jail rule), RSK-004 (cost), ISS-004 (wrong session in ledger; binding check guards).
- **Constraining governance:** ADR-001, ADR-002, CON-001, DEC-007/022, DEC-011/012, DEC-021/036, DEC-028, DEC-029/030/042, DEC-032,
  DEC-038, DEC-040, POL-001, RSK-002; SL-007 design §3, §5, §6.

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
