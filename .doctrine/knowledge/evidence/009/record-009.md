**Setup.** Claude Code 2.1.346 on the host, model Haiku 5.5, effort medium, auto permission mode unless noted. Scratch
`CLAUDE_CONFIG_DIR` logged in to the user's personal account, `--strict-mcp-config`, settings from `spikes/claude/`. The agent
typed the prompts through zmx; the user waived watching. All times UTC, 2026-12-15.
Launch claude-bounds-1, variant `inbox`. The approval dialog was tested in manual permission mode.

**Switches.** Nothing was typed for at least 30 s after each.

| action | `SessionEnd` | `SessionStart` |
|---|---|---|
| `/clear`, typed 04:47:23.6 | 04:47:24.318, reason `clear`, old id | 04:47:24.377, source `clear`, new id |
| `/resume`, selected 04:48:09.143 | 04:48:09.211, reason `resume`, old id | 04:48:09.276, source `resume`, the first session's id |

**End identity.** `Stop` carried the session and prompt id of `UserPromptSubmit` in every completed turn, also after both
switches.

**Esc**

| scenario | Esc | `Interrupt` | reason | `Stop` |
|---|---|---|---|---|
| streamed response | 04:48:51.477 | 04:48:51.598 | `stop` | none in 93 s |
| running command | 04:50:43.892 | 04:50:44.011 | `stop` | none in 93 s |
| approval dialog | 04:52:31.117 | 04:52:31.232 | `permission_denied` | none in 93 s |

Each `Interrupt` carried the session and prompt id of the interrupted turn. After each, a normal control turn logged `Stop`.
The transcript records each interrupt, and the command in the dialog did not run.

**Verdict.** Switches and interrupts are reported, with the right id. zmux EVD-014 found no hook on Esc in Claude Code 2.1.310,
so this depends on the version.
