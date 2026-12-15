# CHR-002: Rescope: current v0.1 brief becomes v0.2; author a tighter v0.1

Decided on RV-001 F-15, 2026-12-15. The current `docs/brief-v0.1.md` becomes the v0.2 target. A
new v0.1 is scoped more aggressively against zmux RFC-001 R1–R10.

**Starting proposal (from F-15), to settle when the new v0.1 is drafted:**
- **In v0.1:** a relational mailbox. Immutable messages, deliveries and acks in plain tables,
  pending mail derived by a view, LISTEN/NOTIFY as the wake hint. Keep the request-ID retry
  check and short transactions.
- **Out until a consumer needs them:** the global journal (streams, revisions, pgrx), harness
  observations, the credit and allowance system (a fixed per-turn cap may do), mutual project
  links.
- **Weigh:** fewer languages (R2: "cheap to add a harness").

**Order.** After the CHR-001 spikes, which decide what wake v0.1 can promise per harness.

**Related:** RV-001 (F-15, F-16, F-17), CHR-001, RFC-001.
