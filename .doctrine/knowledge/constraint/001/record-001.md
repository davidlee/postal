# CON-001: End-of-turn hooks are not guaranteed: an interrupt can end a turn with no end event

Recorded from RV-001 F-5. The user accepted it as a constraint on 2026-12-15.

**Evidence (SL-001 trials, 2026-12-15).** What each harness reports after Esc:

| harness | interrupt report | normal end event | record |
|---|---|---|---|
| Claude Code 2.1.346 | `Interrupt` | no `Stop` in 93 s | EVD-009 |
| Codex 0.177.3 | `Interrupt` | no `Stop` in 86 to 100 s | EVD-003 |
| pi 1.10.0 | `agent_settled` with `aborted: true` | the same event | EVD-004 |

Claude and Codex were tested during a response, a command and an approval dialog; pi during a response and a command.

**Earlier evidence (zmux EVD-014).** In Claude Code 2.1.310, Esc during a streamed response produced no event at all for 70 s,
and the zmx state stayed `working`. So the interrupt report depends on the version, and adapters need a way to recover
without it.

**What this constrains.**
- Do not depend on an end event alone for the per-turn budget reset (brief-full Q18), the turn-end
  footer, or idle availability.
- Treat the interrupt report as an end of turn for these purposes.
- A reset on the next turn start (`UserPromptSubmit` or its equivalent) is one way to recover.
- Keep "idle" apart from "waiting on an approval dialog". zmux maps both `PermissionRequest` and
  `Stop` to `state=blocked`.

Reworded on 2026-12-15 with the user's agreement, after the CHR-001 trials.
