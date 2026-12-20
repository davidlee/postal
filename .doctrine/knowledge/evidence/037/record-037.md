**Setup.** 2026-12-20, on the host `Sleipnir`, in SL-005 PHASE-01. Fresh temporary homes without a login, so each start ended at "Not logged in", after the `init` event that lists the servers
(`claude -p --output-format stream-json --verbose`).

**Observed.**

- `claude mcp add --scope user` wrote `~/.claude.json`, key `mcpServers`, entry `{"type": "stdio", "command", "args", "env"}`.
- With a different server name in each plausible file, the start listed `~/.claude.json`'s as `source: "user"`. It listed none from
  `~/.claude/settings.json`, `~/.claude/.mcp.json` or `~/.claude/.claude.json`.
- With `CLAUDE_CONFIG_DIR=~/.claude`, it listed `~/.claude/.claude.json`'s as `user`, and not `~/.claude.json`'s.
- With a stub that answers (`spikes/mcp.ts`), the unjailed start and one in Claude's jail both gave
  `{"name": "postal_user", "status": "connected", "source": "user"}`. The jail's own `--mcp-config` (quotient) was listed beside it, as `dynamic`.

**Inferred.** The host and the jail home `agent` need the entry in `.claude.json` at the top of the home, beside `.claude/`, since neither
sets `CLAUDE_CONFIG_DIR`. Claude writes that file itself all the time, so a hand edit should be made while no Claude runs in that home, or with
`claude mcp add --scope user`.

**Supports:** SL-005 PHASE-01/EX-5; PHASE-10/EX-1 names this file.
