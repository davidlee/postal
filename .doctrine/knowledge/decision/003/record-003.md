# DEC-003: Blank POSTAL_SOCKET in the agent's shell

Decided by the user, 2026-12-15, in the SL-002 design (inq-8).

**Confirmed by the SL-002 trials** for all three harnesses. `docs/brief-v0.1.md` §4 now has this rule in place of the wrappers
unsetting the variable, accepted by the user on 2026-12-16. The "basis" column is what was known before the trials.

| harness | way to blank it | basis |
|---|---|---|
| Codex | `shell_environment_policy` in its config | Codex 0.177.3 source |
| Claude Code | `CLAUDE_ENV_FILE`, written by a `SessionStart` hook | Claude Code documentation |
| pi | its extension changes `process.env` after reading the value | inferred, not documented |


**Extended, 2026-12-16.** Asked whether an agent's shell should blank `POSTAL_SOCKET` even when its own harness had no socket, the user answered yes.

The reason, from the agent that asked: a launcher registers only when the variable is unset (DEC-009). So a harness that such an agent starts could
register over the main session's run. This is reasoned from the launcher's rules (SL-003, PHASE-10), and not tried with the real harnesses.
