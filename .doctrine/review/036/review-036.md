# Review RV-036 — reconciliation of SL-006

Adversarial-review ledger. Structured findings live in the sister
ledger toml; this prose companion carries the reviewer's framing.

## Brief

<!-- Pre-reading + lines of attack: what this review is probing, the invariants
     it must hold the subject to, and where the bodies are likely buried. Seeded
     at `review new`; the reviewer fills it before raising findings. -->

Conformance audit of SL-006 (wakes and the send cap), PHASE-01 to PHASE-15, at bfaf15d on `main`, in the primary checkout. The code is that of 7c92950, which is
installed; later commits hold documents only. Not a dispatched slice: no candidate branch. Self-audit: one agent raises and responds. An independent code review by Codex
(gpt-6.2-sol) feeds it, because no phase of this slice had a code review; each of its claims is checked here before it becomes a finding.

Lines of attack:

1. **Mechanical conformance:** `doctrine slice conformance 6`, `doctrine slice verify-vt 6`, `just gate`, `doctrine check gate`.
2. **Design against code:** an own reading of the wake rules, `decide`, the mail rules, the store, the socket server, the client, the hook, the wakers and pi's extension against design §2 to §7.
3. **Time of `test-wakes`** (PHASE-08/EX-6), which the run left for this audit.
4. **Commitment ledger:** each decided deviation, PHASE-15's changed words and pairings above all, should be a `[[variance]]`.
5. **Live behaviour:** the outcomes and errors in the log of the installed broker, and the wakes in its database.
6. **Growth:** nothing is pruned, and the check runs each second for each live launch.

Invariants held: no wake is lost without a status that says so; one hint at a time for a launch; an `uncertain` wake is never repeated; nothing under the server's lock or the state lock
waits for a client; the log and a stored reason hold no mail text; nothing that a peer wrote is in a hint or a notice; no rule depends on the end of a turn (CON-001).

## Synthesis

SL-006 does what its user impact promises. A message wakes an idle Claude Code, Codex or pi, and the first reply wakes the sender. The six pairings and one to many passed on the
installed 7c92950. Since midnight the installed broker has ended 45 hints, all `requested`, and has logged no failure. `just gate` (24, 23 and 24 s) and every VT pass. The wake rules, the
one hint at a time, the table of failures, the cap and the turn reports match design §2 to §6, and the invariants of the brief hold.

**How it works, by one example.** A `send` stores the message with a wake that is `waiting`. The next check decides in `next-step` (`broker/core/wakes.lisp`), a pure function with one clause for each
row of design §2's table, and commits `attempting` before anything is sent. The connection's own thread then writes the wake from its outbox (`broker/socket-server.lisp`). So a crash at any point leaves a
status that is true or `uncertain`, and nothing is hinted twice by guesswork. The tests that bear on it: `broker/t/core/wakes-test.lisp` for the rules, `broker/t/wakes-test.lisp` for the faults over sockets.

**The independent review** by Codex (gpt-6.2-sol) found no lost or doubled wake, and nothing in the locks, the descriptors, the migration or retirement. It rated two of its six findings major. Both are
true, and both were rated lower here on evidence: the growing query takes 0.7 ms at 100,000 deliveries (F-6), and a request sent after its limit misleads nobody (F-7).

**The time of `test-wakes`** (F-1) is settled: accepted as it is. The criterion holds with no margin, but the suite is far from being the longest part.

What drifted is text: the design, the scope and the brief still spoke of one fixed hint for all harnesses (F-2).

**Standing risks**

- **RSK-001 is live.** A jailed agent now starts turns in unjailed ones. Only the words of the hint stand between, and nothing enforces them. This is the user's accepted risk (DEC-032), and the largest one here.
- **Wakes rest on undocumented behaviour** of Claude's inbox and of `codex queue`. `requested` does not prove a turn. The checks with real harnesses have to run after each update of a harness.
- **A question can stay without an answer** in an unjailed Codex, whose review can deny the reply (ISS-003, accepted).
- **A session start can report nothing** (ISS-001, open). The first prompt repairs it.
- **There is no backup** of the database, which now also holds the wakes (CHR-009, open).

**Accepted tradeoffs:** F-1 and F-6 to F-10. None of them locks anything in: each can be changed later in one place.

## Reconciliation Brief

### Per-slice (direct edit)
- F-2, design.md §1: the row for DEC-032 becomes "One fixed hint, never peer text, which warns that mail is not from the user; Claude's also names its wake (§7)."
- F-2, design.md §5: name `take-result` in `core/wakes.lisp`, the rule for a result (running hint, its ID, its carrier).
- F-2, design.md §7, "The shared client": `wake(conversation: string | undefined, id: string)`, and that the ID is the hint's.
- F-2 and F-10, design.md §7, "How each harness is woken": Codex without a conversation is `no-effect` and runs nothing. A server that ends by itself kills its `codex queue`; one that is ended by a signal leaves it to finish.
- F-2, slice-006.md: "The hint" in the scope and the matching line of "Done when": one fixed text, and in Claude also the start of the hint's ID.
- F-5, selector registry: `doctrine slice selector add` with `spikes/**` as design-target. Mirror: one row in design.md §8, "Code impact".

### Governance/spec (REV)
- None. DEC-032 already holds the changed words. ADR-001, ADR-002, POL-001 and CON-001 hold as they are.

### Done in this audit
- F-1: `docs/development.md`. F-2: `docs/brief-v0.1.md` §6. F-3: `commitment-ledger.toml`. F-4: RV-033 concluded.

## Reconciliation Outcome

### Direct edits applied
- F-2: design.md §1, the row for DEC-032: never peer text, and Claude's hint names its wake.
- F-2: design.md §5 names `take-result`, the rule for a result.
- F-2: design.md §7, `Waker.wake` takes the hint's ID.
- F-2, F-10: design.md §7, "How each harness is woken": Codex without a conversation is `no-effect` and runs nothing. What happens to a `codex queue` when its server ends.
- F-2: slice-006.md, "The hint" in the scope and its line in "Done when": in Claude also the start of the hint's ID.
- F-5: selector registry. `spikes/**` was `scope-relevant` and is now `design-target`, with its row in design.md §8, "Code impact". Conformance:
  0 undelivered. The files of `spikes/` are no longer undeclared; what is left are doctrine's own records, which are not code.

### Governance
- None needed, so no revision.

### Fixed in the audit / tolerated
- F-3 and F-4 were fixed in the audit. F-1 and F-6 to F-10: tolerated, and F-11: aligned, with the reasons in their dispositions.

Reconcile pass complete. Hand off to /close.
