# Notes SL-004: Real launchers register launches

Durable per-slice scratchpad — tracked in git. The place to lift anything from a
disposable phase sheet (`.doctrine/state/.../phase-NN.md`) that must survive
`rm -rf` before the slice close-out audit harvests it.

## Harvest
<!-- single-copy: updated in place each harvest; ids only, never restated content -->
fresh-as-of: 2026-12-18 · design/inquiring (rev 19) · a30ac9a

### Produced
- research.md (gitignored, `research/`) — governance and code map across postal, ~/flakes, zmux
- DEC-013 — postal-launch reports, postal-run execs
- DEC-014 — jail registration in add-runtime at /run/postal; warn when missing
- DEC-015 — harness config ships in harness/, installed into homes
- inq-2, inq-3, inq-6, inq-7, inq-8 — slice-local answers held in the design run (`doctrine design show SL-004`)
- IMP-001 closed as promoted to this slice

### Learned
- EVD-032 — real `zmx list` (zmx 1.0.2) matches the launcher's parser
- EVD-031 — pi gives a tool call its conversation ID (CHR-008, same session)

### Open
- sufficiency-accepted — the user's act; a fresh agent is assessing sufficiency first
- postal push to GitHub — needed by the ~/flakes input (inq-3); only with the user's consent
- step 4 — Codex env_vars for the postal MCP server (inq-6)
- ~/flakes backlog — remove hcom packages and function (inq-7); not yet minted
