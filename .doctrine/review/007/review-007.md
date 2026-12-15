# Review RV-007 — design of SL-003

Adversarial-review ledger. Structured findings live in the sister
ledger toml; this prose companion carries the reviewer's framing.

## Brief

**Read:** `.doctrine/slice/003/design.md`, then `slice-003.md`, DEC-001 and DEC-003 to DEC-012, ADR-001, ADR-002, POL-001 and
`docs/brief-v0.1.md`. The slice's `notes.md` has the trials behind the claims about zmx, SBCL, PostgreSQL and JSON.

**Hold the design to:**

- A live launch is never retired by mistake, and a jail never loses its socket while its launch lives.
- A launch acts only for itself, and a reused name inherits nothing.
- No transaction and no lock waits on a client, on zmx or on a wake.
- The current conversation changes only on a report from the main session, or when a new run clears it.
- A harness always starts, with or without postal.

**Attack above all:**

- Section 4, the tables of inputs: a `hello` or a report that arrives while the launch retires or changes run.
- Section 2, the evidence from zmx, and the start-up order.
- Section 3: what steps 4 and 5 will need that would be a breaking change to add later.
- Section 6: rules without a test, and tests that would pass on a wrong broker.
- Whether something simpler would do.

**Settled by the user, so raise only with new evidence:** DEC-005 to DEC-012. Limits that the design accepts are listed at the end of section 2,
and in section 3 for reports that arrive out of order.

F-1 to F-4 were raised by pi and recorded by the responder. They need a raiser's verdict.
