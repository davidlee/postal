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

**Two ways to prevent it.** Both were tried with a working adapter, and then with a broken one (`codex exec` on the host, server command
`false`):

| setting | after a switch | broken adapter |
|---|---|---|
| `[mcp_servers.postal] required = true` | adapter at once, wakes work | Codex does not start: "required MCP servers failed to initialize" |
| `[features] mcp_lazy_stdio_startup = false` | the same: codex-13-rewind, 74 ms after `SessionEnd`; codex-13-newlate, at the switch. Each then had wakes work, three of three and two of two after the prompt | Codex starts and answers |

The feature covers all of the user's stdio servers: each starts with every conversation, as it would without a cached tool list.

**Required, with no broker** (`codex exec` on the host, `required = true`, 14:19 to 14:20 UTC). Codex started and answered in all three
cases: the socket path did not exist, `POSTAL_SOCKET` was blank, and it was unset. Control: the server command `false`, exit 1. So a
required adapter is safe if it answers Codex first and connects to the broker in the background, as the stub does.

**Supports:** attachment replacement, Codex: verified with either setting. With neither, the launch becomes unreachable.
