# Review RV-004 — reconciliation of SL-001

Adversarial-review ledger. Structured findings live in the sister
ledger toml; this prose companion carries the reviewer's framing.

## Brief

Conformance audit, kept light at the user's request: the code is throwaway, so its quality is not reviewed.
The evidence records outlast the slice, so they get the attention. Surface: the primary tree at 668c336.

Lines of attack:

- Do the markers, times, ids and event orders in EVD-001 to EVD-010 match the raw broker log?
- Does each verdict meet the criteria in design section 7: a new turn with the marker, and a control and a window for each
  negative?
- Are the exit criteria met, and are the exceptions agreed?
- Are the logins gone, the flake unchanged, and the committed files free of credentials?

## Synthesis

**The evidence holds.** All 23 wake markers in EVD-001, EVD-002, EVD-007, EVD-008 and EVD-010 appear in the raw log, at the
recorded times. Every idle wake has its own new turn, and the busy Claude wakes arrive inside the running turn as recorded. The
boundary events in EVD-003, EVD-004 and EVD-009 match the log: the order, the ids, the interrupt reasons and the absence of
`Stop` after each Esc. One figure could not be checked, the `--resume` delay in EVD-001 (F-3). No verdict depends on it.

**Exit state.** Every row of the design section 7 table has a record, except row 4, whose trial was not due. CHR-001's questions
are answered or marked not tested. `flake.nix` was never changed in a commit. Both scratch homes are logged out. `node --test spikes/` passes.

**Not re-verified here:** screen-only observations, such as the channel warning text and the framing shown to the model, and the
`codex sandbox` exit codes. These rest on the trial notes. The user agreed with all verdicts (VH-1) and waived
watching the Claude trials.

**Accepted:** the scratch directory stays (F-2), and the direct sandbox runs lack one control (F-5).

**Standing risks, for the adapter design:**

- The Claude inbox message format is undocumented (EVD-007).
- Codex reports a conversation switch only at the next prompt, and its own background threads report on the launch socket
  (EVD-003). DEC-001 must account for both.
- `codex queue` exits 0 even when an interrupted session will not wake (EVD-001).

## Reconciliation Brief

### Per-slice (direct edit or slice verb)

1. **Selectors (F-1).** `doctrine slice selector rm 1 spikes/ flake.nix`, then
   `doctrine slice selector add 1 --intent design-target 'spikes/**' '.doctrine/knowledge/evidence/**'`.
   Check with `doctrine slice conformance 1`: only record bookkeeping should stay undeclared. Mirror this in the
   "Design-target selectors" line of design.md section 8, and say there that `flake.nix` is left out because its edit is never committed.
2. **design.md section 7, "Afterwards" (F-2).** Replace "delete `$SCRATCH`": the directory is kept by the user's decision of
   2026-12-15, for the adapter design.
3. **design.md section 8 table (F-4a).** Add `spikes/mcp.ts`, `spikes/trial.sh` and `spikes/reach.test.ts`.
4. **design.md section 9 (F-4b).** CON-001 was reworded within this slice, with the user's agreement (af4e982).
5. **slice-001.md, Open questions (F-4c).** Close the Codex sandbox question: `connect()` is refused with network access off and
   allowed with it on (EVD-006).
6. **design.md section 4 (F-4d).** Codex must start in its own git repo, `$SCRATCH/clean`. Elsewhere under `$HOME` it reads
   the real `~/.codex/config.toml` as project config.

### Governance/spec (REV)

None.

## Reconciliation Outcome

The user agreed to the exact wording of all six edits on 2026-12-15.

### Direct edits applied

- Selectors (F-1): `spikes/**` and `.doctrine/knowledge/evidence/**` are the design targets; `spikes/` and `flake.nix` are removed.
  `slice conformance` now reports 48 conformant, 0 undelivered, and 6 undeclared, all record bookkeeping. design.md section 8 mirrors this.
- design.md sections 2 and 7 (F-2): the scratch directory is kept.
- design.md section 8 table (F-4a): `spikes/reach.test.ts`, `spikes/mcp.ts` and `spikes/trial.sh` added.
- design.md section 9 (F-4b): CON-001 was reworded within this slice.
- slice-001.md, Open questions (F-4c): the Codex sandbox question is closed with EVD-006.
- design.md section 4 (F-4d): Codex starts in `$SCRATCH/clean`.

The design run stays locked and was not updated: at reconcile, design.md is edited directly. `design materialise` would undo
these edits.

### REVs completed

None needed.

### Settled in the audit

- F-3: fixed in EVD-001. F-5: tolerated, with the reason in the ledger. F-6: CHR-003. The gate therefore did not run at close.
