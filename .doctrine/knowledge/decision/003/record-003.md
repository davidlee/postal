# DEC-003: Blank POSTAL_SOCKET in the agent's shell

Decided by the user, 2026-12-15, in the SL-002 design (inq-8).

Confirmed or overturned by the SL-002 trials. Until then `docs/brief-v0.1.md` §4 (the wrappers unset it) stands.

| harness | way to blank it | basis |
|---|---|---|
| Codex | `shell_environment_policy` in its config | Codex 0.177.3 source |
| Claude Code | `CLAUDE_ENV_FILE`, written by a `SessionStart` hook | Claude Code documentation |
| pi | its extension changes `process.env` after reading the value | inferred, not documented |
