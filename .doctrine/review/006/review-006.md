# Review RV-006 — reconciliation of SL-002

Adversarial-review ledger. Structured findings live in the sister
ledger toml; this prose companion carries the reviewer's framing.

## Brief

Conformance audit of the primary tree at 609303b. The probe code is throwaway, so its quality is not reviewed. The evidence, the table and
the brief outlast the slice, so they get the attention. The auditor also ran the trials.

Lines of attack:

- Are the markers and times in EVD-011 to EVD-030 in the raw broker log, and did each "works" wake start its turn?
- Does every table cell have a record with the same verdict, and every negative a control?
- Do the brief and DEC-002 to DEC-004 say what the user ruled, and no more?
- Were RV-005's fixes made, and did the trials use them?
- Is the cleanup in design section 6 done, and are the commits free of credentials and of the `flake.nix` edit?

## Synthesis

**The evidence holds.** Every marker and every millisecond time in the twenty records is in the raw log. All wakes recorded as working show
their own turn there, or the running turn where the record says so. The wakes recorded as failing show the failure, or no turn. The
nested-session controls and the isolation `hello` lines are there too.

**The table holds.** Each of its 36 cells has a record with the same verdict. 32 are verified. In two the case does not
arise (an old adapter reconnecting, in Claude and pi). Two are unsupported, and the user accepted both mitigations. None is release-blocking.

**RV-005** is verified and done. Its fixes are in the probes, and the trials depended on them.

**State:** `node --test spikes/` gives 25 passes, `just gate` is green, `flake.nix` was never changed in a commit, and a pattern search of
the slice's changes found no credentials.

**Not re-verified here:** what was seen only on screen or only in a harness's own session file. These rest on the records.

**Standing risks, for the adapter and broker design:**

- A harness update can change any cell. Claude's inbox format is undocumented, and Codex's adapter start was read in its source.
- A broken postal adapter stops Codex from starting (EVD-024). The user accepted this.
- After a conversation switch in Codex, an early wake can run an unseen turn that acknowledges mail (EVD-028). Accepted.
- Codex's automatic approval review thread was not tried (EVD-027).

## Reconciliation Brief

### Per-slice (direct edit)

1. **design.md section 3 (F-1).** "Main session" and the `isMain` test case: `transcript_path` must contain `session_id`, as corrected in
   the trials (EVD-027).

### Governance/spec (REV)

None.

## Reconciliation Outcome

### Direct edits applied

- design.md section 3 (F-1): the corrected main-session rule and its test case. The user had already accepted the rule, for the brief,
  on 2026-12-16.

The design run stays locked and was not updated, as at SL-001: `design materialise` would undo this edit.

### REVs completed

None needed.

### Settled in the audit

- F-3: EVD-003 has a correction note. F-5: CHR-006. F-2 and F-4: tolerated, with reasons in the ledger. F-6: aligned.
