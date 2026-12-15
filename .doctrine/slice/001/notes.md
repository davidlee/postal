# Notes SL-001: Harness wake spikes

Durable per-slice scratchpad — tracked in git. The place to lift anything from a
disposable phase sheet (`.doctrine/state/.../phase-NN.md`) that must survive
`rm -rf` before the slice close-out audit harvests it.

## Harvest
<!-- single-copy: updated in place each harvest; ids only, never restated content -->
fresh-as-of: 2026-12-15 · design (pre-research) · 255bbd3

### Produced
- Pre-slice (2026-12-15): RFC-001, RV-001 (done), DEC-001, CON-001, RSK-001, RSK-002, CHR-001, CHR-002; zmux b2934a8 (RFC-001 R8, DEC-022).

### Learned
- Host facts behind RV-001 F-19 (PG peer auth → superuser; jailed-agents `exposePostgres`) live in RV-001 F-3/F-19 detail.

### Open
- CHR-001 questions (this slice). Slice-scope open questions: jpi extra bind without editing jailed-agents.nix; Codex sandbox AF_UNIX connect.
- RSK-001, RSK-002 (accepted, tracked). CHR-002 waits on this slice.
