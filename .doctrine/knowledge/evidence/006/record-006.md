**Setup.** codex-cli 0.177.3, `codex --no-daemon`, on the host. Scratch `CODEX_HOME` with the user's own ChatGPT login, model
`gpt-6-luna`. Probe hooks and the stdio MCP stub from `spikes/codex/`. All times UTC, 2026-12-15.

`reach.ts`: exit 0 connected, exit 10 connection error. Every check had a host control with exit 0 before and after, except
where noted.

| run under `workspace-write` | network | result |
|---|---|---|
| in session, codex-3, 04:17:51 | on | exit 0 |
| in session, codex-4, 04:36:37 to 04:36:41 | off | `EPERM`, exit 10 |
| `codex sandbox` directly | on | exit 0 (control after only) |
| `codex sandbox` directly | off | `EPERM`, exit 10 (control after only) |

In codex-4 the command ran inside the sandbox, with approvals `on-request` and no approval asked. The MCP stub, which Codex
starts outside the sandbox, stayed connected throughout.

**Verdict.** A postal CLI run by Codex's shell tool cannot rely on the socket. The MCP child can.
