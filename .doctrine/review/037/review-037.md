# Review RV-037 — design of SL-007

Adversarial-review ledger. Structured findings live in the sister
ledger toml; this prose companion carries the reviewer's framing.

## Brief

<!-- Pre-reading + lines of attack: what this review is probing, the invariants
     it must hold the subject to, and where the bodies are likely buried. Seeded
     at `review new`; the reviewer fills it before raising findings. -->

Critical reviewer A (postal.14), with orrery.54 as author and responder.
At inquiry revision 23, all eleven questions were resolved. The slice, accepted
DEC-035 through DEC-042, brief §§3–8, and existing broker and client boundaries
are sufficient to begin drafting, subject to the user's sufficiency assent.
Review each drafted section as it becomes available, then examine the complete
design for interactions across sections.

- Address migration and backfill, human versus launch identity, null notice
  sender, and isolation of launch-only wake, turn, claim and cap state.
- Replay of mutating requests before resolving a changing bare name or short
  ID, with authorization and canonical identity preserved across retries.
- Message and delivery ID usability, historical identity after name reuse, and
  project attribution for the human mailbox and stranded notices.
- Tail subscription history/live handoff, publication after commit, event
  order, maximum frame size, bounded outbox and visible reconnect gaps.
- Notification safety at the argv and markup boundaries, bounded execution,
  restart and retry behavior, and preservation of committed mail.
- Admin socket restrictions, cap override persistence and current-turn
  counting semantics, including concurrent sends and changes.
- Read-only observations, CLI escaping and framing, fault tests, host
  packaging, and actual jailed-socket isolation.
