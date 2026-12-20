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

## Synthesis

SL-005 does what its user impact promised. An agent in Claude, Codex or pi, jailed or not, can list its project's peers, claim a role, send,
read, reply, acknowledge, and hear that a message stranded. PHASE-11 showed it on the installed 094478f in all seven starts, across a broker
restart, and with Codex starting while the broker was down. `just gate` (22 s), `doctrine check gate` and every VT pass. Limits, error codes,
the migration, stranding, claims (DEC-008) and replay match the design. The invariants held: the log carries sizes, never mail text; a jail
sees only its own socket and mail; a nested start gets no mailbox (DEC-003).

What drifted is mostly the design's text, not the behaviour. Five decisions taken during the run are better than the text they replaced
(F-2 MCP command, F-3 delimiters, F-4 input type, F-5 host install, F-16 the conflict rule) and go to reconcile. One scope line was wrong in
the other direction: the slice called cross-project mail a non-goal, yet `send` never checked projects (F-14). The user ruled to keep it:
addressing is per launch, discovery per project.

The live checks found what the tests could not: the guide's `jailed-pi-research` start gets no mailbox (F-9), and agents trip on the two
kinds of ID (F-10, F-11). Codex's warning about hooks in two files ends by moving postal's hooks into `hooks.json` (F-8, user ruling).

Standing risks:
- IMP-004 (F-6): a `send` whose answer is lost cannot be checked, so it may be sent twice or not at all. Rare (check 12's restart did not
  cause it), but silent.
- RSK-003: PostgreSQL's text for a failed check can carry mail text into the log; only a broker fault reaches it.
- RSK-001: with F-14 allowed, a jailed sender can write to an unjailed agent of another project if it has the launch ID. Nothing wakes
  anyone yet, so an agent reads mail only when told; the inbox marks a jailed sender.
- IMP-003: deliveries are not indexed by message.

Accepted tradeoffs: `name-reused` confirms that a name is live somewhere (F-7, user ruling); `postal_reply` keeps its delivery-ID field
(F-11). The PHASE-10 test run that reached the user's own PostgreSQL was an ad-hoc script, not a repo test: the repo's suites require
`PGHOST` and the TypeScript harness refuses a non-throwaway cluster (tests/testing.ts:615).

## Reconciliation Brief

### Per-slice (direct edit)
- F-1: selector registry — `doctrine slice selector rm 005` the bare design-target selectors (broker/core, broker/migrations, broker/t,
  harness, hook, mcp, protocol/examples) and `add` them as `<dir>/**`, plus client/*.test.ts, client/testing.ts, tests/**, biome.json,
  tsconfig.json, justfile as design-target; design.md §6 mirrors it.
- F-2: design.md §4 — the MCP server command: Claude `node` with `${HOME}/.local/lib/postal/mcp/postal-mcp.ts` in `args`; Codex
  `sh -c "exec node ~/.local/lib/postal/mcp/postal-mcp.ts --harness codex"`; cite EVD-038.
- F-3: design.md §4 — inbox text between begin/end lines that carry the delivery ID, and why.
- F-4: design.md §3 — the core takes one input, `mail-received`, with a read set owned by `mail`; a standing replaces `stored-launch`.
- F-8: design.md §4 — Codex hooks are installed in `.codex/hooks.json`, not `config.toml` (user ruling); EVD-040.
- F-14: slice-005.md non-goals — "cross-project mail" becomes "cross-project discovery"; design.md §3 `send` — the recipient may be a live
  launch of any project; discovery (`list-agents`) stays per project.
- F-16: design.md §3 error table — `request-conflict`: the same ID as a recorded request (send, reply, ack, self-identify) with another type
  or other content.
- F-17: design.md §4 failure table — a set socket with no `POSTAL_RUN` gets its own text.
- F-12: commitment-ledger.toml — a `[[variance]]` for F-2, F-3, F-4, F-5, F-8, the self-identify result shape (`applied`, `agent`), and the
  hook's 1 s counted from process start, each on its commitment, citing notes.md.
- F-13: conclude RV-031 as raiser: the design was locked through the design run without this ledger.

### Governance/spec (REV)
- F-5: DEC-016 — postal's files go to the host's home as well as the jail homes; CHR-010 likewise if open.

### Fix-now in code (batch before reconcile, not reconcile's surface)
- F-8, F-9, F-10, F-14 (test), F-15, F-17, F-18, F-19: one sub-orchestrator charter, then reinstall to the homes.

## Reconciliation Outcome

### Direct edits applied
- F-1: selector registry. The bare-directory design-target selectors were replaced with `<dir>/**`. Added as design-target:
  client/*.test.ts, client/testing.ts, tests/**, biome.json, tsconfig.json, justfile and spikes/** (the PHASE-01 probes). Conformance:
  0 undelivered. 26 undeclared, all doctrine records (evidence, backlog, observation) and notes.md, which are not code.
- F-2, F-8: design.md §4 "Config and install". The real MCP command forms, with the reason (EVD-038), and Codex hooks in `.codex/hooks.json` (EVD-039, EVD-040).
- F-3: design.md §4. The begin and end lines carry the delivery ID, and the text says why.
- F-4: design.md §3 "What `decide` gets". One input, `mail-received`, with read sets owned by `mail` and standings instead of `stored-launch`.
- F-14: slice-005.md non-goals. "cross-project mail" became "cross-project discovery". design.md §3 `send` now takes a launch of any project, and discovery stays per project.
- F-16: design.md §3 error table. `request-conflict` applies only to recorded request types.
- F-17: design.md §4 failure table. A socket with no `POSTAL_RUN` gets its own row.
- Also design.md §3: the `self-identify` result holds the entry under `agent`. design.md §4: the hook's 1 s limit counts from the start of the process.
- F-12: commitment-ledger.toml has 8 `[[variance]]` rows, all realisation: C-39 ×2, C-30, C-19, C-20, C-03, C-14, C-38.
- F-13: RV-031 concluded as raiser.

### Governance
- F-5: DEC-016 was corrected in place by an appended correction (`doctrine knowledge edit --body-mode append`), as DEC-022 and
  DEC-023 were. REV-002 (`reconcile-sl-005`) was opened, but a revision cannot target a DEC, so it was abandoned with no rows. Its
  narrative says why. CHR-010 was already resolved.

### Follow-up / tolerated
- F-6: follow-up, IMP-004. F-7 and F-11: tolerated, with the reasons in their dispositions.
- The fix-now code items (F-8, F-9, F-10, F-14 test, F-15, F-17, F-18, F-19) landed before reconcile (4415b78, 22ea05e, f4ab451) and are installed at 3d4e8a9.

Reconcile pass complete. Hand off to /close.
