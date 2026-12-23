# Review RV-050 — reconciliation of SL-008

Adversarial-review ledger. Structured findings live in the sister
ledger toml; this prose companion carries the reviewer's framing.

## Brief

Conformance audit of SL-008 (rallies) after all 18 phases, at HEAD e1fef71, in the primary checkout. The slice was
driven serially (super-orchestrator seat, `/execute` order), not by `/dispatch`, so no candidate branch exists: the
surface reviewed is `main`.

Lines of attack:
1. **Mechanical evidence.** `slice conformance` (design §11 vs touched paths), `slice verify-vt` (every VT witness
   findable), `just gate` and `doctrine check gate` (green, inside the 30 s budget).
2. **Commitment ledger.** 544 commitments, 9 variances, 6 deferred: is each variance written back to the design, and does
   each deferral have an owner?
3. **Design vs as-built.** The design was locked before execution. The Autonomy log in notes.md records about 15 phases
   of "local readings". Which of them fix contract or observable behaviour that the design does not state?
4. **Scope promise vs real use.** PHASE-18 (trial without a referee) and PHASE-15 (real refereed run) tested the User
   Impact claim on the host. Do the findings of their code reviews (RV-047..049) reveal design contradictions?
5. **Invariants held:** DEC-049 (no wake of the other party before binding); DEC-058 (refusal budget per hold);
   DEC-059 (nudge budget); ADR-001 (no waiting on the referee in a request); the plan's no-test-dropped rule.

Out of scope: re-opening mechanism verified by RV-042, RV-044, RV-045 and RV-046.

## Synthesis

**Closure story.** SL-008 delivers what it designed. The broker owns a turn between two launches, with or without a
referee. Turn-driven wakes replace Q16 inside a rally. A rally ends on the referee, a close, a human stop or the limit.
The stop guard and the nudge backstop prevent a dropped ball. The host proved it: the trial rally without a referee ran
to its limit with no human input (PHASE-18). Three real refereed runs, on doctrine-rv over RV-047..049, passed the turn
on the ledger's `awaiting` (PHASE-15). Conformance is clean in substance: 143 paths conform, and every undeclared touch
is traced in the Autonomy log. The gate is green.

The audit found no defect in what was built against what was decided. The gaps are in what the records say:
- The VT citations were missing, so verify-vt was red (F-1). Fixed in the audit.
- One wording error came from the design (F-2). The code half was fixed in the audit.
- The design text does not yet carry the plan's variances (F-4) or the execution-time readings (F-5).
- The file list and the selector registry are stale (F-3).
- The scope's User Impact promise is wider than what a refereed rally can do alone (F-6).
- Two design contradictions came out of the real run's code review (F-7, F-8).
- The governance edits that the design defers to close-out are still owed (F-10).

**Standing risks.**
- *Stop deadline across binding or pause (F-7, ISS-011).* In a rare ordering, the holder gets one spurious nudge and
  spends one nudge from the budget. The behaviour is bounded, but it ships until the user chooses the contract.
- *Authority to act on a turn (F-6, IDE-004).* In a refereed rally, a woken party may decline to act on a peer's brief.
  The rally then stalls on authority, not on postal. Until IDE-004 is decided, the opener's user must authorise each
  party.
- *Gate headroom (F-9, CHR-011).* The gate measures 29–31 s against a 30 s budget. The next broker test goes over.
- *Notices framed as peer mail (IMP-008, ISS-008),* and the quiet last message at the limit (ISS-010). These are UX
  costs seen in the trial and are owned in the backlog.

**Tradeoffs consciously accepted.**
- An `ack` does not restart condition c's 30-minute clock; a stop attempt does (§2 over §4). The user delegated this
  choice and the planner made it (C-154, C-156, C-164).
- The gate may overrun its budget during the run without halting it (user ruling, 2026-12-23). Tests were not dropped.
- PHASE-15 is complete with variance C-539 (user ruling, 2026-12-23).
- F-7 and F-8 are reconciled as design truth: the design now names the known gap, and the backlog item owns the
  decision. This is chosen over a code change in this slice, because both items say the user chooses the contract first.

**For the human: one route through it.** A refused stop in a rally:
1. The Claude or Codex `Stop` hook runs `client/stop-attempt.ts`.
2. It polls `stop-check` on the launch socket.
3. In `broker/broker.lisp`, the broker reads the rally and the attempt (`store.lisp`).
4. The pure core decides: `broker/core/rally.lisp` `stop-check-answer`, which applies §7 rules 1–6. The words come from
   `stop-check-words`, the line fixed by F-2.
5. If the holder is still unresolved after 5 s, the tick (`check-rallies`) records the stop as allowed. That is the
   place where F-7 lives.

The tests that bear on this route: `broker/t/core/rally-test.lisp` (notice-text, stop-check), `broker/t/rally-tick-test.lisp`,
`hook/postal-hook.test.ts`, `client/stop-attempt.test.ts`, and the end-to-end tests run by `just test-rally-e2e`.

Sources behind the decisions: DEC-058 (refusal budget per hold) is the rule F-2 restores, `doctrine knowledge show
DEC-058`. DEC-059 (nudges) bounds F-7's harm, `doctrine knowledge show DEC-059`. DEC-052 (end notices) is the side the
code takes in F-8, `doctrine knowledge show DEC-052`. IDE-004 is the open authority question,
`doctrine backlog show IDE-004`.

`/walkthrough` of the stop guard, or of the referee run (`broker/referee.lisp`), is available if wanted.

## Reconciliation Brief

### Per-slice (direct edit)

- **F-2 · design.md §7 (l.899):** "after 3 refusals in a turn postal lets you stop" → "after 3 refusals while you hold
  the turn postal lets you stop". The code already says this (audit commit). Then close ISS-009.
- **F-3 · selector registry (load-bearing), design.md §11 (mirror):**
  - `doctrine slice selector rm 8 mcp/server.ts`. It registers `TOOLS` generically and needed no edit. Keep it
    scope-relevant if wanted.
  - `doctrine slice selector add 8` design-target: `client/rally-text.ts`, `client/stop-attempt.ts`,
    `broker/core/notification.lisp`, `biome.json`, `tsconfig.json`, `cli/**/*.test.ts`, `client/**/*.test.ts`,
    `harness/**/*.test.ts`, `hook/**/*.test.ts`.
  - Add the same rows to §11's table.
  - Rerun `doctrine slice conformance 8`. The remaining undeclared paths should be doctrine records only.
- **F-4 · design.md, the plan's variances:**
  - §4 `ack` row and "activity" prose: an `ack` asks the referee but records no `:party-acted` (C-154, C-164).
  - §4 `stop-check` row: the holder's stop attempt records `:party-acted` (C-156).
  - §3 `:rally-opened` gains `:holder`. An open without a referee is stored `open`, with the opener as holder, and
    hold_started_at = notice_at = the open (C-117).
  - §4: `rally.lisp` uses `wakes.lisp` (for `see`) and never `mail.lisp` (C-143).
  - §3 view `holder-attempt`: the oldest unresolved attempt in the hold, else the latest (C-147).
  - §11 hook timeouts: `Stop` 5 s, `Interrupt` 2 s (C-432).
  - §10 gate time: 28 s of 30 at plan, with test-broker the critical path (C-461). Current figures: 29–31 s (CHR-011).
  - RV-046 F-11:
    - §4 `rally-tick` row lists `:rally-noticed`, `:stop-resolved` and `:stop-allowed`.
    - §4 `report-turn` row: the column of `:turn-started` is `launches.turn_at`.
    - §2/§4 name rule 7's `(:rally-bound :rally :holder)`.
    - §4 Each-input table: `referee-answered` and `rally-stop` read the holder's open wakes and pre-mint notice IDs
      (C-543).
- **F-5 · design.md, the execution-time readings.** The source is notes.md, Autonomy log, each phase's "local readings"
  line.
  - §3 (facts and columns): the PHASE-01 column effects and `stop-allowed-since-notice-p`. The PHASE-17 `fresh` set is
    read at `make-broker` and left only after a committed tick.
  - §6 (protocol): the PHASE-02 bounds (`limit` > 20 `field-too-long`, ≤ 0 or non-integer `bad-message`; `referee` ≤ 64).
    The PHASE-04 stop-check target generation (asked + 1), `words` on every stop-check answer in a live rally, and the
    report-interrupt answer (`{rally, state}` or `{}`). The PHASE-07 `rally-stop` prefix resolution (DEC-039,
    `ambiguous-id`). The PHASE-05 rule that a reply to a notice is refused ("use ack").
  - §4 (core and tick): one ask per tick (restart, else fresh, else the 60 s timer). The stop deadline and the drop are
    exclusive in one tick. An end notice on retirement or a new run goes only to the other party. Close text runs the
    send rules, and its answer has no `rally`.
  - §5 (referee): the argv is `[path, reference]`. An `:ask-referee` whose generation is already claimed is not carried
    out. A signal reads as `exit-nonzero`.
  - §8 (surface):
    - The rally tail event fields. `turn-passed` adds `from`, `to`, `round` and `limit`. `:rally-bound` and
      `:rally-noticed` give no event.
    - `round` = min(limit, floor(passes/2)+1).
    - Notices are `turn-notice` and `rally-notice` message events, and tail filtering stays client-side.
    - CLI line formats, including `rally stop` printing `rally <id8> ended <reason>`.
    - The agent show text uses the full rally ID.
    - A sender-less notice notifies with the title "postal: rally notice".
  - §7 (hooks): stop words are used only on `hold: true`. An Interrupt without a valid turn does not connect. pi's
    aborted guard reads `ctx.signal?.aborted`.
  - §9 (launcher): jj runs with git's environment minus `GIT_*`, with `LC_ALL=C`. "Outside" means the stderr prefix
    `Error: There is no jj repo`. jujutsu is appended last to postal-launch's PATH.
- **F-6 · slice-008.md User Impact, design.md §1:** postal carries a rally to its end unattended. A party's authority to
  act on its turn comes from its user, not from postal or the peer: two authorisations in the PHASE-15 refereed run
  (C-539). IDE-004 owns how that grant is given. A rally without a referee needs no such input (PHASE-18).
- **F-7 · design.md §4 tick step 3, §7 rule 6:** state the known behaviour. A stop attempt that starts while the rally
  is `binding` or `paused`, and is unresolved when the rally opens, is recorded as allowed by step 3. This can nudge at
  once and spend a nudge. ISS-011 owns the contract decision and the change.
- **F-8 · design.md §4 ("learns of the rally only from its first turn notice"):** add "…unless the rally ends while
  binding, when it gets a quiet end notice (§2, DEC-052)". ISS-012 owns any change.
- **F-10 (scope part) · slice-008.md Risks:** refresh from the design (RV-041 F-7).

### Governance/spec (REV)

- **F-10 · DEC-038:** the socket and request table is extended by DEC-063 (rally-open, rally-close, rally-show,
  stop-check, report-interrupt; human rally-stop, rally-show). REV modify, "extended by", not superseded (C-443).
- **F-10 · DEC-040:** the tail events are extended by DEC-063 (nine rally events and two notice kinds). REV modify (C-443).
- **F-10 · DEC-045:** refresh the "design, not code" wording from the design (RV-041 F-7, C-445). REV modify.
- **F-10 · RSK-001:** confirm that the 5a147aa amendment covers rallies and referees: repeated wakes, bounded by the
  jail rule. If it does not, REV amend (C-444).
- **F-10 · doctrine IMP-538 (cross-repo, not a postal REV):** note in the doctrine repo that `awaiting` needs a named
  meaning (C-446).

## Reconciliation Outcome

The user invoked `/reconcile & close`. I took that as agreement to apply the brief as written.

### Direct edits applied
- **F-2:** design.md §7 words: "while you hold the turn". The code was fixed at audit. ISS-009 is closed.
- **F-3:** the selector registry: `mcp/server.ts` removed; 9 design-target selectors added (`client/rally-text.ts`,
  `client/stop-attempt.ts`, `broker/core/notification.lisp`, `biome.json`, `tsconfig.json`, and the TS test globs). §11's table
  is updated to match, and its `mcp/server.ts` row removed. `doctrine slice conformance 8` now reports 0 undelivered, and the 25
  undeclared paths are doctrine records only.
- **F-4:** design.md:
  - §3: `:rally-opened` carries `:holder` (C-117); `holder-attempt` (C-147).
  - §4: rally.lisp uses wakes.lisp (C-143). Each-input table: the ack is not an act (C-154, C-164); the stop attempt records
    `:party-acted` (C-156); the `report-turn` column is `launches.turn_at`; the `rally-tick` facts; the reads of
    `referee-answered` and `rally-stop` (C-543); rule 7's `:rally-bound`.
  - §11: hook timeouts (C-432). §10: the gate time (C-461).
- **F-5:** design.md: the execution-time readings, in §3 (fact columns, `stop-allowed-since-notice-p`), §4 (ask per tick, the
  fresh set, steps 3 and 4 exclusive, claims, the close answer, notice replies, signal → `exit-nonzero`), §5 (argv, registry,
  runner start failure), §6 (limit and referee bounds, report-interrupt answer, stop-check words, `ambiguous-id`, round, tail event
  fields and client-side filtering), §7 (Interrupt turn, pi aborted guard, shared stop attempt), §8 (CLI forms, full ID in agent
  text) and §9 (jj environment, refusals, PATH order).
- **F-6:** design.md §1 (authority paragraph), §10 (the real run's results) and slice-008.md User Impact ("As delivered").
- **F-7:** design.md §4 tick step 3: the known gap, owned by ISS-011.
- **F-8:** design.md §2 (end notices while binding) and §4 rally-open: qualified, owned by ISS-012.
- **F-10, scope part:** slice-008.md Risks: Order, Gate budget, and new lines for IDE-004 and ISS-011/012.

### Governance
- **DEC-038, DEC-040:** each now records that DEC-063 extends it (`doctrine knowledge edit`, appended prose). These are knowledge
  records, which a REV cannot target (it takes SPEC, PRD, REQ, ADR, POL and STD). REV-003 was created for them, then abandoned
  with no rows.
- **DEC-045:** already refreshed at design (RV-041 F-7, verified). No write.
- **RSK-001:** already carries the rally and referee amendments (the "downwards only" and "Rally referees" paragraphs). No write.
- **IMP-538 (doctrine):** already names the values of `awaiting` and that it means whose turn. No write.

### Follow-ups carried (not reconcile writes)
- CHR-011 (F-9), ISS-011 (F-7), ISS-012 (F-8), IDE-004 (F-6).
