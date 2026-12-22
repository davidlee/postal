# SL-007 notes

## Harvest
<!-- single-copy: updated in place each harvest; ids only, never restated content -->
fresh-as-of: 2026-12-22 · design (drafting, run rev 25) · in the commit after 18ae3cc

### Produced
- scope (6838413, 18ae3cc, revised again against the decisions); research artefact `research/research.md` (gitignored)
- DEC-035, DEC-036, DEC-037, DEC-038, DEC-039, DEC-040, DEC-041, DEC-042; DEC-035 supersedes DEC-018
- ASM-001
- design run dr-01a29ae6…: inquiry done (inq-1..11), sufficiency accepted, stage drafting

### Learned
- ISS-004, found while running this design: a pre-spawned Claude Code session took this launch's identity
- Gate measured 2026-12-22: 23 s; `test-broker` (19 s) is the critical path

### Open
- RV-037: postal.14's incremental design review; its six drafting obligations (messages `ea02cf7c`, `723c7b0f`) must be met by design.md
- ASM-001, held
- ISS-004

## User rulings

- 2026-12-22: the notification (`notify-send -u critical`) is the main need; a thread view is in scope; the body is an argument (zsh `C-x C-e` edits);
  one slice, no split. `tail` may become its own chore if it is more than a session.
- 2026-12-22: the notifier command defaults to `/run/current-system/sw/bin/notify-send`.
- 2026-12-22: escaping is likely to want tuning in use (ASM-001).
- Each design question was ruled by the user; the basis is in the design run's journal.
