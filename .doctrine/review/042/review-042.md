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

## Synthesis

Reviewer A reviewed all eleven sections incrementally from drafting revision 41 to revision 68. Thirty-three findings were raised and independently rechecked against their original failure traces and recorded responses; thirty-two fix-now repairs and the user-approved F-25 design change are verified. Findings covered rally ownership, wake cancellation, stop and interrupt behavior, storage constraints, referee freshness and process lifecycle, request replay, protocol truthfulness, historical project attribution, launcher worktree detection, and verification coverage. The remaining implementation obligation is to realize the design and exercise its specified broker, hook, subprocess, adapter, and real-run witnesses, including the current design's timing and round-limit behavior. This is a design-level review; no implementation or runtime certification is implied.
