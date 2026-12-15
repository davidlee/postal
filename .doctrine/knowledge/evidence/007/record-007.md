**Setup.** Claude Code 2.1.346 on the host, model Haiku 5.5, effort medium, auto permission mode unless noted. Scratch
`CLAUDE_CONFIG_DIR` logged in to the user's personal account, `--strict-mcp-config`, settings from `spikes/claude/`. The agent
typed the prompts through zmx; the user waived watching. All times UTC, 2026-12-15.
Launches claude-inbox-1 and claude-bounds-1, variant `inbox`.

**Method.** The stub wrote an auth line with `CLAUDE_CODE_MESSAGING_TOKEN`, then one `user` line, to
`CLAUDE_CODE_MESSAGING_SOCKET`. Both variables reached the MCP child. No `crossSessionInbound` setting was changed.

| run | marker | wake sent | `UserPromptSubmit` with the marker |
|---|---|---|---|
| idle | `4dad6414` | 04:43:15.442 | 04:43:15.503, new turn |
| idle, repeat | `fa598816` | 04:44:36.953 | 04:44:37.017, new turn |
| idle, after `/resume` | `d0b1b415` | 04:48:45.017 | 04:48:45.089, new turn |
| idle, after Esc | `387292cf` | 04:50:31.282 | 04:50:31.343, new turn |
| busy, during a 45 s command | `e59394b7` | 04:43:38.952 | 04:44:15.549, same `prompt_id` as the running turn |

In the busy run the command was not disturbed (exit 124 from its own timeout). The message was queued at once and reached the
model after the command's result, before the next model request.

**How it appears.** In an idle wake the marker follows "Another Claude session sent a message:". Claude then adds text that
tells the model to treat it as a teammate's request, never as the user's approval. The transcript records origin `peer`
with the sender's verified process id, which was the MCP child's.

**Verdict: works.** The socket and its auth line are documented. The format of the message line is not: it was
read from the binary, so a Claude update may change it.
