**Setup.** Claude Code 2.1.346 on the host, model Haiku 5.5, effort medium, auto permission mode. Scratch `CLAUDE_CONFIG_DIR`
logged in to the user's personal account, `--strict-mcp-config`, `--dangerously-load-development-channels server:postal`,
settings from `spikes/claude/`. The agent typed the prompts through zmx; the user accepted the warning and waived watching.
Launch claude-channel-1. All times UTC, 2026-12-15.

| run | marker | wake sent | `UserPromptSubmit` with the marker |
|---|---|---|---|
| idle | `78ebeafd` | 04:56:34.035 | 04:56:34.102, new turn |
| idle, repeat | `1e64b8d1` | 04:57:44.091 | 04:57:44.160, new turn |
| idle, after Esc | `b5a6262e` | 04:58:10.752 | 04:58:10.819, new turn |
| busy, during a 45 s command | `befe82b6` | 04:56:53.975 | 04:57:30.485, same `prompt_id` as the running turn |

The command in the busy run was not disturbed. The documentation says that events sent to a busy session arrive on the next
turn; here the event arrived within the running turn, after the command's result.

**How it appears.** `<channel source="postal" wake_id="78ebeafd">`, then the body. The `meta` field of the notification became
an attribute. Claude added no text of its own around the message. The transcript records origin `channel`, server `postal`.

**Startup warning**, shown before the session opens: "WARNING: Loading development channels.
--dangerously-load-development-channels is for local channel development only. Do not use this option to run channels you have
downloaded off the internet." The choices were "I am using this for local development" and "Exit". The session then showed
"server:postal · no MCP server configured with that name", although the channel worked.

**Not tested:** a wake after `/resume`, and whether the warning returns on every start.

**Verdict: works, gated** by the flag and the warning. A session started unattended waits at the warning.
