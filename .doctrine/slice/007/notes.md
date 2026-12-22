# SL-007 notes

## Harvest
<!-- single-copy: updated in place each harvest; ids only, never restated content -->
fresh-as-of: 2026-12-22 · design (reviewing, run rev 44) · 45c2385

### Produced
- scope (6838413, 18ae3cc, revised again against the decisions); research artefact `research/research.md` (gitignored)
- DEC-035, DEC-036, DEC-037, DEC-038, DEC-039, DEC-040, DEC-041, DEC-042; DEC-035 supersedes DEC-018
- ASM-001
- design run dr-01a29ae6…: inquiry done (inq-1..11), sufficiency accepted, drafting-ready attested by postal.15 (rev 26)
- design.md sec-1..9 (adopted rev 44 after RV-038 repairs); 24 design-target selectors recorded (draft.selectors discharged, rev 33); stage reviewing at rev 40

### Learned
- ISS-004, found while running this design: a pre-spawned Claude Code session took this launch's identity
- Gate measured 2026-12-22: 23 s; `test-broker` (19 s) is the critical path

### Open
- RV-037 done: 12/12 findings verified by postal.14 (responder label orrery.54, answered by postal.15)
- RV-038 (run's pass RV): two pi reviewers raised F-1..F-16; 14 verified, F-4 and F-5 routed control, answered, to be transcribed at /plan. Fresh-eyes pass by postal.14 requested 2026-12-22 (message 912a04c4)
- sec-5 publishes tail events after commit, before the state lock is released: named in the design as a refinement of DEC-040 (reviewer agrees); no new DEC recorded; user not yet asked whether to record one
- reviewing runbook: review.scope (scope vs DEC-035..042 and design), review.selectors, review.passes; user's section-reviewed for sec-1..9, review-disposed (RV-037 conducted), design-accepted
- ASM-001, held
- ISS-004

## User rulings

- 2026-12-22: the notification (`notify-send -u critical`) is the main need; a thread view is in scope; the body is an argument (zsh `C-x C-e` edits);
  one slice, no split. `tail` may become its own chore if it is more than a session.
- 2026-12-22: the notifier command defaults to `/run/current-system/sw/bin/notify-send`.
- 2026-12-22: escaping is likely to want tuning in use (ASM-001).
- Each design question was ruled by the user; the basis is in the design run's journal.
