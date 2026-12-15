**Setup.** As in the Codex wake record, one jailed session per switch, 2026-12-15, UTC.

| switch | default: new adapter | `required = true`: new adapter |
|---|---|---|
| rewind | Old one gone at 10:53:06.911. None after 30 s, nor after a normal turn: both wakes failed. One at 10:54:50, when the agent called `postal_probe`. | 10:59:30.345, 69 ms after the old conversation's `SessionEnd` |
| `/fork` | None until the agent called the tool, 10:53:53 | 10:59:29.706 |
| `/new` | None until the agent called the tool, 10:54:03 | 10:59:29.707 |
| `/resume` | Session codex-3, 10:48: none after 30 s, nor after a normal turn | 10:59:46.836 |

With `required = true` (`-c mcp_servers.postal.required=true`, codex-6-*), three wakes after each switch all started a turn, the last
one at least 45 s after the prompt that followed the switch. In codex-6-newlate the last two, `0cef5329` and `8def9deb`, came after the old
adapter had gone. The 60 s starts again when a wake runs a turn in the old conversation.

**Cause**, from the 0.177.3 source: the feature `mcp_lazy_stdio_startup` is on by default. It defers a stdio server whose tool list is
already cached in the process (`core/src/session/mcp_runtime.rs:408`, `codex-mcp/src/connection_manager.rs:797`). A required server is
exempt (`config/src/mcp_types.rs:333`).

**Corrects EVD-003**, which saw a new MCP child "at the moment of each switch". Probable reason: the SL-001 stub offered no tools, so
there was no tool list to cache.

**Cost.** Codex waits for a required server at start-up, and may refuse to start if it fails. The adapter must start and answer
without a broker. The stub does.

**Supports:** attachment replacement, Codex: verified with `required = true`; without it, the launch becomes unreachable.
