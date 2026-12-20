# Review RV-032 — reconciliation of SL-005

Adversarial-review ledger. Structured findings live in the sister
ledger toml; this prose companion carries the reviewer's framing.

## Brief

<!-- Pre-reading + lines of attack: what this review is probing, the invariants
     it must hold the subject to, and where the bodies are likely buried. Seeded
     at `review new`; the reviewer fills it before raising findings. -->

Conformance audit of SL-005 (mailbox and agent tools), PHASE-01 to PHASE-11, at d6c24b8 on `main`, in the primary checkout. Not a dispatched
slice: no candidate branch. Self-audit: the seat that drove the run raises and responds.

Lines of attack:

1. **Mechanical conformance:** `doctrine slice conformance 005` against the selector registry; `just gate`, `doctrine check gate`,
   `doctrine slice verify-vt 005`.
2. **Design vs code:** every decision the run logged as differing from `design.md` (notes.md "Autonomy log" and the per-phase lines marked
   "for `/audit`"), plus an independent read of design §3–§5 against the broker, client, MCP server, hook and pi extension.
3. **Commitment ledger:** each decided deviation should appear as a `[[variance]]` on its commitment.
4. **Live behaviour (PHASE-11):** checks 10–18 by hand on the installed 094478f; what they showed that the design or the guide did not foresee.
5. **Governance:** DEC-016 (install), DEC-003 (blank socket), DEC-008 (claims), RSK-003, IMP-003, IMP-004.

Invariants held: the log holds no mail text; a jail sees only its own socket and mail; a nested start gets no mailbox; a lost answer does
not silently duplicate or lose a message; the install only adds postal's entries.
