# Notes SL-005: Mailbox and agent tools

Durable per-slice scratchpad — tracked in git. The place to lift anything from a
disposable phase sheet (`.doctrine/state/.../phase-NN.md`) that must survive
`rm -rf` before the slice close-out audit harvests it.

## Harvest
<!-- single-copy: updated in place each harvest; ids only, never restated content -->
fresh-as-of: 2026-12-20 · design locked (run revision 42) · f170c8e (nothing committed since)

### Produced
- SL-005 design locked: design.md, run dr-01a28cc2 at revision 42; RV-031 disposed waived (informal passes); slice scope and selectors updated
- DEC-016..DEC-024 from the run; DEC-025 minted (conversation reports wired); corrections appended to DEC-022 and DEC-023
- uncommitted: design.md, slice-005.md/.toml, notes.md, DEC-022/023/025 records; gate (`doctrine check gate`) not run, no code changed

### Learned
- none routed to memory. Process fact for the notes: a quotient `judgement` pi run cannot write into the checkout (read-only), so its report must come back as the final reply.

### Open
- CLI follow-up slice, not yet created
- `docs/brief-v0.1.md` §9 build order stale
- plan's first probes: pi `registerTool`, Codex hooks and env, Codex `_meta.threadId` (EVD-027), 960 KiB inbox budget
- RSK-002, CHR-009 carried from the slice

## Review passes (RV-031)

Three informal passes on the design draft:

1. pi first pass: 10 findings.
2. GPT (gpt-6.2-sol): 9 findings.
3. pi, verify only: 5 slips, fixed.

What changed: revisions R-1 to R-24a in design.md (design run revisions 32 to 36). Among them: the `send` rule order and its codes;
`not-yours` for unknown IDs; `mail.lisp` as a leaf; `self-identify` recorded and refused with `old-run`; an `inbox` budget of 960 KiB
with `more`; no mail text in the log; the rollback note. Q1 (only `self-identify` carries a conversation, DEC-022 corrected) and Q2
(wire conversation reports now, DEC-025) were answered by the user. The scope gained DEC-025, and selectors for `hook/` and
`docs/development.md`.

Not verified. The plan must probe these first:

- pi's `registerTool` API: no code in this repository uses it.
- Codex support for `SessionStart` and `UserPromptSubmit` hooks, and whether a hook's environment still holds `POSTAL_SOCKET`.
- Codex `_meta.threadId` on a tool call (spike, EVD-027).
- The `inbox` budget of 960 KiB under real escaping.

No further review pass is needed. Slips in the recipe go to red/green tests.

## Open follow-ups

- The CLI follow-up slice does not exist yet.
- `docs/brief-v0.1.md` §9: the build order is stale (CLI after wakes).
