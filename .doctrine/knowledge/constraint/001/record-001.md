# CON-001: End-of-turn hooks are not guaranteed: an interrupt can end a turn with no end event

Recorded from RV-001 F-5. The user accepted it as a constraint on 2026-12-15.

**Evidence (zmux EVD-014).**
- In Claude Code, pressing Esc during a streamed response produced no event for 70 s, not even
  `Stop`. The zmx state stayed `working`.
- Pressing Esc on a dialog produced no `Stop`.
- Codex fires a separate `Interrupt` hook. pi uses `agent_settled`.

**What this constrains.**
- Do not depend on an end event alone for the per-turn budget reset (brief-full Q18), the turn-end
  footer, or idle availability.
- A reset on the next turn start (`UserPromptSubmit` or its equivalent) is one way to recover.
- Keep "idle" apart from "waiting on an approval dialog". zmux maps both `PermissionRequest` and
  `Stop` to `state=blocked`.

CHR-001 probes this per harness.
