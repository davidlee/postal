# Review RV-042 — design of SL-008

Adversarial-review ledger. Structured findings live in the sister
ledger toml; this prose companion carries the reviewer's framing.

## Brief

<!-- Pre-reading + lines of attack: what this review is probing, the invariants
     it must hold the subject to, and where the bodies are likely buried. Seeded
     at `review new`; the reviewer fills it before raising findings. -->

Reviewer A, incremental pass over SL-008 drafting revision 41, sections 1–2.
Probe the transition table with concrete traces, especially bound identity,
state and timer transitions, wake/stop liveness, round and nudge budgets,
concurrent rally membership and failed binding. Hold it to ADR-001,
DEC-048–053, DEC-057–059, DEC-061 and existing report/wake semantics.
Later sections will be examined as they are written, including storage,
request replay, referee process safety, hook behavior and verification.

### Human ruling on F-25 (2026-12-22)

Asked in the review session: “I favor `postal rally show` for F-25. Do you approve that scope change?” The user replied “yes”. This approves the move of rally summaries to `postal rally show` / `postal_rally_show`, with per-message status retained. Relayed to the author for synchronization of the slice scope and DEC-063 and re-disposition of F-25.
