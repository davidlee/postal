# REV REV-002 — reconcile SL-005

Revision — a pending revise-intent against authored governance/spec
truth. The structured `[[change]]` payload lives in the sister `revision-NNN.toml`;
this prose companion carries the rationale and the free-text before/after excerpts
for prose-body section edits.

## Rationale

<!-- Why this revision: what authored truth needs to change and why, the scope of
     the staged delta, and (for ADR/POL/STD/prose rows) the before/after excerpts
     the structured payload only labels. Seeded at `revision new`. -->

## Reconcile narrative

- [RV-032 F-5]: the only governance item in SL-005's brief is DEC-016, a decision record. A revision cannot target a DEC
  (`revises` takes SPEC, PRD, REQ, ADR, POL or STD), so DEC-016 was corrected in place with `doctrine knowledge edit --body-mode
  append`, as DEC-022 and DEC-023 were at RV-031. CHR-010 is already resolved; nothing to change. This revision carries no rows
  and is abandoned.
