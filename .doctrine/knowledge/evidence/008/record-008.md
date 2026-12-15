**Setup.** Claude Code 2.1.346 on the host, model Haiku 5.5, effort medium, auto permission mode unless noted. Scratch
`CLAUDE_CONFIG_DIR` logged in to the user's personal account, `--strict-mcp-config`, settings from `spikes/claude/`. The agent
typed the prompts through zmx; the user waived watching. All times UTC, 2026-12-15.
Launch claude-rewake-1, variant `rewake`: no MCP stub, `"asyncRewake": true`, `"timeout": 3600`.

| run | marker | waiter pid | wake sent | `UserPromptSubmit` with the marker |
|---|---|---|---|---|
| idle | `08dfe676` | 2137581 | 04:44:54.152 | 04:44:54.224, new turn |
| busy, during a 45 s command | `4a1ca23b` | 2139069 | 04:45:10.656 | 04:45:47.609, same `prompt_id` as the running turn |
| idle, repeat | `7b39a8b1` | 2149450 | 04:46:02.653 | 04:46:02.719, new turn |

Before each wake one waiter was live, armed by the latest `Stop`. The command in the busy run was not disturbed.

**How it appears.** "Stop hook blocking error from command "Stop": [postal:…] ping", inside a task notification. The model
answered the idle wakes by offering to inspect the hook configuration.

**Limits.** The waiter takes one wake and ends at its timeout. Claude raised no error about 3600 s, but no waiter ran for longer
than a few minutes here. By design of the stub, a session idle past the timeout has no waiter until its next `Stop`.

**Verdict: works**, with misleading framing and a bounded idle time.
