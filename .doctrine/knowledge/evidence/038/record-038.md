**Setup.** 2026-12-20, on the host `Sleipnir`, in SL-005 PHASE-01. **A negative result** for design §4 "Config and install" and PHASE-10/EX-1 and EX-2, which give the server as
`node ~/.local/lib/postal/mcp/postal-mcp.ts`. In every case below the file existed.

| args | Codex (`codex exec`, `required = true`) | Claude (`mcpServers` in `~/.claude.json`) |
|---|---|---|
| `~/...` | exit 1: "required MCP servers failed to initialize: postal" | `failed` |
| `$HOME/...` (Codex), `${HOME}/...` (Claude) | exit 1, the same | `connected` |
| absolute path | started, answered | `connected` |
| `command = "sh"`, `args = ["-c", "exec node ~/..."]` | started, answered | not tried |

Hook commands are not affected: both harnesses run those through a shell (the hook record).

**Inferred.** The home path is the same on the host and in the jails, so one absolute path fits all homes of one user, but not a
fragment meant for any user.

**Meaning.** PHASE-10 must choose a form that works. Open for `/consult`: an absolute path that the install guide fills in, or `sh -c` in Codex and
`${HOME}` in Claude.
