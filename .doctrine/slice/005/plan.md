# Plan SL-005: mailbox and agent tools

`plan.toml` has the phases and their criteria. `commitment-ledger.toml` quotes each commitment of the locked design (run revision
42) beside the criteria that meet it. RV-031 has no routed findings, so the commitment ledger has no review rows. This file explains
the order.

## Overview

```mermaid
flowchart LR
  P1["1 probes"]
  subgraph broker
    P2["2 storage"] --> P4["4 pure core"]
    P3["3 protocol"] --> P4
    P4 --> P5["5 broker,<br/>socket tests"]
  end
  subgraph adapters
    P6["6 client"] --> P7["7 MCP server"]
    P6 --> P8["8 pi extension"]
    P9["9 hook"]
  end
  P3 --> P6
  P5 --> P7
  P1 -. "EX-3" .-> P7
  P1 -. "EX-1" .-> P8
  P1 -. "EX-2" .-> P9
  P7 --> P10["10 harness config,<br/>install guide"]
  P8 --> P10
  P9 --> P10
  P10 --> P11["11 install,<br/>verify by hand"]
```

A solid arrow means "needs". A dotted arrow means the phase needs that probe's result, or a `/consult` outcome if the result is
negative. The order of work is the order in `plan.toml`, 1 to 11.

## Why this order

- **Probes first (1).** Four harness behaviours carry the adapter design and nothing in the repository exercises them: pi's
  `registerTool`, Codex's `SessionStart` and `UserPromptSubmit` hooks, the hook environment after Claude's blanking hook, and Codex's
  thread ID in `_meta`. A negative result changes PHASE-07, PHASE-08 or PHASE-09, so it should be known before any adapter code
  exists. The broker phases do not depend on the probes and need not wait for them.
- **Broker before adapters (2 to 5).** The adapters are thin and only useful against a broker that answers. Storage and protocol (2,
  3) are independent: one is SQL and fact writers, the other is the wire forms in both languages. The pure core (4) needs both: it
  produces the facts that 2 writes, from the structs that 3 reads. The broker wiring (5) builds the read sets and carries the key tests
  that need a real socket and database.
- **Protocol owns the TypeScript builders (3).** `client/protocol.test.ts` requires a builder for every valid request example, so the
  examples and the builders must land in the same commit for the gate to stay green.
- **The client (6) needs only the protocol (3).** Its tests use a fake broker, as `client/connection.test.ts` does today. It could run
  beside 4 and 5; it follows them because one writer at a time is simpler.
- **The MCP server (7) needs the broker (5)** for its cross-process test, which also automates CHR-007's restart check against a real
  broker restart.
- **pi (8) and the hook (9)** each need only their probe and the client. The hook reuses `client/main-session.ts` and `client/report.ts`.
- **Config and the guide (10), then the host (11).** The harness fragments name files that 7 to 9 create. Phase 11 changes the user's
  broker and harness homes, so it asks first, and it is where the done-when items are checked with real harnesses.

## Choices made here, within the design

- **The inbox budget is chosen in the pure core.** `mail` receives up to 51 pending rows and picks the entries that fit in 960 KiB,
  measuring each encoded entry. This keeps the rule unit-testable. PHASE-05 checks it against real encoding over the socket: twenty
  64 KiB messages, and one 64 KiB message of control characters.
- **Each new TypeScript directory joins the gate in the phase that creates it.** `mcp/` in 7, `harness/pi/*.test.ts` in 8
  and `hook/` in 9: `tsconfig.json`, biome, eslint and the `test-client` recipe, whose glob today covers only `client/*.test.ts`.
- **The 15 s wait is shortened in the in-process tests** through `times`, so the gate stays within 30 s (POL-001).
- **Process tests go in a new file, `broker/t/mail-test.lisp`.** `requests-test.lisp` is already 675 lines.
- **Every phase except the first and last has a gate row** (a VA), so each exit criterion has a proof.

## Not in a phase

- **Governance revisions** the design implies (DEC-015's table, ADR-002's stale line, `~/flakes` SPEC-003, `docs/brief-v0.1.md` §9) are
  written by `/reconcile` after audit (commitment C-54, deferred).
- **The research advisory** reports drift in `slice-005.md` and `design.md` only, no source file. The research was not restamped.

## Risks

| Risk | Where it is met |
|---|---|
| A probe fails (pi tool API, Codex hooks, hook environment, `_meta`) | PHASE-01/EX-4: `/consult` before the dependent phase; EN-2 of 7, 8 and 9 |
| The gate outgrows 30 s with new process and cross-process tests | Each phase records its time; tests shorten waits; timeouts are tested in-process |
| A request type is parsed (3) before the broker handles it (5) | PHASE-03/EX-5: the tests that used `send` as an unknown type change; no socket test sends a new type until 5 |
| The Claude "MCP config" file is not yet named in `harness/` | PHASE-01/EX-5 finds it; PHASE-10/EX-1 names it |
| An older broker refuses the database after `0002` | PHASE-10/EX-3 documents the order and the rollback; PHASE-11 upgrades the broker first |
| Hand-edited homes drift (DEC-015) | PHASE-11, with the user's consent |
