# Notes SL-008: Rallies: a broker-owned turn between two agents, with an optional referee

Durable per-slice scratchpad — tracked in git. The place to lift anything from a
disposable phase sheet (`.doctrine/state/.../phase-NN.md`) that must survive
`rm -rf` before the slice close-out audit harvests it.

## Design triage (2026-12-22, run dr-01a29b57)

Map: `doctrine design tree SL-008` (inq-1..inq-24). Summary only; the map is the record.

- **Shaping decisions (human, 2026-12-22), to become DECs:** any agent opens (inq-2); 20 round trips, opener may lower (inq-3);
  referee = config command by name (inq-13); jail downwards only (inq-11); SL-007 first (inq-7).
- **Defaults to confirm:** referee in opener's worktree (inq-15); `POSTAL_REFEREE_<NAME>` env registry (inq-14); cap as today (inq-10).
- **Design questions:** two-step open, as ADR-001 forbids waiting on the referee in a request (inq-4); rally membership of mail (inq-5);
  close and human stop (inq-6); turn-notice wake + DEC-028 carve-out (inq-9); referee as effect then fact (inq-16); failures (inq-17);
  doctrine adapter under ADR-002 (inq-18); backstop nudge under CON-001 (inq-22); surface (inq-24).
- **Spike candidates:** continuation turn ID and cap reset (inq-20); stop-guard speed and stale turn (inq-21); RSK-004 context threshold (inq-23).
- **Risks:** RSK-001 (widened by repeated wakes; bounded by jail rule), RSK-004 (cost), ISS-004 (wrong session in ledger; binding check guards).
- **Constraining governance:** ADR-001, ADR-002, CON-001, DEC-007/022, DEC-011/012, DEC-021/036, DEC-028, DEC-029/030/042, DEC-032,
  DEC-038, DEC-040, POL-001, RSK-002; SL-007 design §3, §5, §6.

## Review passes (2026-12-22, run revision 72)

- RV-041: review of the decisions before drafting; 9 findings, concluded.
- RV-042: adversarial review of every section as drafted (reviewer A, a separate Claude session); 33 findings, all verified,
  concluded at run revision 68.
- RV-043: the run's reviewing-stage ledger; no findings yet.

What a further pass would probe: the draft was patched finding by finding across §2–§10, so the risk now is seams between sections, not
missing mechanism. A pass should read the stop attempt (§3 `stop_attempts`, §4 tick step 3, §6 replay column, §7 rules 1–6) and the
pause (§2 rule 11, §3 `:rally-paused`, §7 Interrupts) end to end for one consistent story, check that every §3 fact appears in a §4
input row, and check that every §10 witness names something the sections define. It does not need to re-open mechanism RV-042 verified.
Worth doing before lock, and cheap: one reader, one sitting.

## Harvest
<!-- single-copy: updated in place each harvest; ids only, never restated content -->
fresh-as-of: 2026-12-22 · design run dr-01a29b57 drafting rev 66 · after d8292a9

### Produced
- scope (c1d774c); research artefact `research/research.md` + `raw/` (gitignored), incl. stop-hook addendum
- backlog: ISS-005, IDE-001, IDE-002, RSK-004; RSK-001 amended; doctrine IMP-538 (a267bbb59)
- DEC-043..063 (5a147aa, 37809db); RV-041 (concluded, 5a147aa); RV-042 (37809db, d8292a9); `design.md` §1–§11 (run rev 66)

### Learned
- broker sees turn start only; wakes exist only per delivery (research.md Thread 2)
- all three harnesses can refuse a stop and continue (research.md addendum); CON-001 still forbids relying on it alone
- RV-037 records the wrong responder (ISS-004)
- `read-inbox` builds a stranded notice for any non-`message` kind (store.lisp:378–411) — new kinds need a third branch (RV-042 F-26)

### Open
- RV-042: F-16, F-19, F-27 re-disposed, awaiting reviewer A's verification; F-25 contested — scope item 1 (`postal status`) vs `postal rally show` needs the human's assent in-session, then sync scope + DEC-063
- RV-041 F-7, F-8 follow-ups: refresh scope Risks and DEC-045 "design not code" framing
- design run: `drafting-ready` act withheld until RV-042 settles; then reviewing (human-only)
