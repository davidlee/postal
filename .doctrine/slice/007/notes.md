# SL-007 notes

## Harvest
<!-- single-copy: updated in place each harvest; ids only, never restated content -->
fresh-as-of: 2026-12-22 · ready (plan reviewed; phase sheets materialised) · after 88ab540

### Produced
- scope (6838413, 18ae3cc, revised again against the decisions); research artefact `research/research.md` (gitignored)
- DEC-035, DEC-036, DEC-037, DEC-038, DEC-039, DEC-040, DEC-041, DEC-042; DEC-035 supersedes DEC-018
- ASM-001
- design run dr-01a29ae6…: inquiry done (inq-1..11), sufficiency accepted, drafting-ready attested by postal.15 (rev 26)
- design.md sec-1..9 (adopted rev 46 after RV-038 repairs; all attested and design accepted by the user, locked rev 51); 24 design-target selectors recorded (draft.selectors discharged, rev 33); stage reviewing at rev 40

- plan.toml (15 phases; order 1–4, 15, 5–14), plan.md, commitment-ledger.toml (188 rows, 59 proofs, needs edges, one realisation variance on C-178)
- RV-039 (commitments, 5 findings) and RV-040 (sequencing, Codex gpt-6.2-sol, 20 findings): all verified, done

### Learned
- ISS-004, found while running this design: a pre-spawned Claude Code session took this launch's identity
- Gate measured 2026-12-22: 23 s; `test-broker` (19 s) is the critical path

### Open
- RV-037 done: 12/12 findings verified by postal.14 (responder label orrery.54, answered by postal.15)
- RV-038: F-4 and F-5 (route control, answered) are transcribed: F-4 on PHASE-02/EX-1, EX-2, PHASE-03/EX-4, PHASE-05/EX-2, EX-4; F-5 on PHASE-04/EX-2, PHASE-07/EX-2, EX-3 (table in plan.md). RV-039's reviewer confirmed each criterion fails against the named incorrect candidate. Their raiser verify on RV-038 is still outstanding (await raiser). postal.14's oversized live-agent list is PHASE-05/EX-6.
- Further review pass (written 2026-12-22, after RV-038's last pass): none needed before lock. RV-037 (12) and RV-038 (24, three reviewers) cover the design. A third prose pass would probe the same seams again: the tail stream (savepoint, publish under the state lock, subscriber bound), CLI liveness and reconnect, and name and prefix resolution. Those are settled by the tests sec-9 names, not by more prose, and the plan places them early.
- DEC-040 wording ("published with the effects" vs sec-5's "after the commit, before the lock is released"): amendment proposed; user locked without ruling on it, so DEC-040 is unchanged and the design's refinement note stands
- ASM-001, held (PHASE-14/EX-4)
- Design sec-9's 'test-human through tests/relay.ts' is met by the Lisp lost-commit pattern instead (variance on C-178); the relay is used end to end for cap (PHASE-13/EX-6)
- PHASE-05 interim: cap/queues/thread/tail answered wrong-socket until their phases (RV-040 F-18, F-20)
- ISS-004

## User rulings

- 2026-12-22: the notification (`notify-send -u critical`) is the main need; a thread view is in scope; the body is an argument (zsh `C-x C-e` edits);
  one slice, no split. `tail` may become its own chore if it is more than a session.
- 2026-12-22: the notifier command defaults to `/run/current-system/sw/bin/notify-send`.
- 2026-12-22: escaping is likely to want tuning in use (ASM-001).
- Each design question was ruled by the user; the basis is in the design run's journal.
