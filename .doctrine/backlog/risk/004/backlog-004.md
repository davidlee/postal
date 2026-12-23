# RSK-004: Waking an agent with a large context after its prompt cache expires spends a whole context's worth of input tokens

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Raised by the human, 2026-12-22, during SL-008 research.

**Risk.** A wake starts a model turn, and that turn sends the session's whole context as input. While the harness's prompt cache is warm, most of that input is a cheap cache read. Once the cache has expired, the whole context is sent again at full price, plus the cost of writing the cache. For a session near the end of its context (e.g. over 220k tokens), one wake after a long idle spends hundreds of thousands of input tokens to deliver a few hundred bytes of mail.

- Claude Code: the cache expires after 1 hour on the human's subscription (human, 2026-12-22). Codex, pi and other platforms: unknown.
- The worst case is the common one for postal: the agents most likely to be woken are long-running ones, and wakes often arrive after a long idle.
- Pricing ratios (cache read vs uncached input vs cache write) are to be confirmed from the providers' docs; the order of magnitude is roughly 10× between a cache read and a fresh read.

**Made worse by:**

- SL-008 rallies: every turn wakes a party, and dropped-ball nudges wake again. A rally of 20 round trips between two large sessions, with slow turns, can re-warm the cache many times.
- Retried wakes (3 attempts, DEC-027) and stranded-notice wakes (DEC-034).
- IDE-001 (operator): an operator that nudges stalled sessions pays the same cost.

**Mitigations to weigh:**

- The broker learns each session's context size and last turn time (from the hook: transcript size, or a harness-reported token count) and holds or quiets wakes for an exhausted session after the cache window. Mail waits for a natural turn, as group mail does (Q14).
- A wake budget per session, in tokens rather than counts.
- Show context size and cache age in `postal status` / `queues`, so the sender (or the human) can choose a fresh session instead.
- For rallies: refuse to open, or warn, when a party is above a context threshold; prefer handing over to a fresh session (doctrine `/handover`).

**Related:** SL-008, IDE-001, DEC-027, DEC-034, brief-full Q14.

## Field data (2026-12-23, EVD-044)

In orrery SL-051's rallies the designer (Claude) was woken at about 145k
context in the inquiry and 230k to 269k in the review. Turns were 1 to 3
minutes apart, so the cache was probably warm for most wakes (inference).
The real cost was context quality: the human forced a handover at about
280k, where the results decline. A wake budget alone does not address that;
see IDE-001's note on driving a handover.
