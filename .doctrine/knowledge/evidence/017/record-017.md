**Setup.** 2026-12-15, UTC. Claude Code 2.1.346, Haiku 5.5, effort low, `jcl` (`--dangerously-skip-permissions`), scratch `CLAUDE_CONFIG_DIR`,
`--strict-mcp-config`. Launches claude-1, claude-2; claude-3 on the host.

| trial | marker | result |
|---|---|---|
| idle | `263eadb8`, `ac49d2c4` | New turn 71 ms and 66 ms after the wake. In the session file as a `user` entry of origin `peer`. |
| busy | `54ea62e3` | Sent 09:56:48 during a 45 s command. Reached the model at 09:57:16.7 in the same turn (same `prompt_id`), after the command. |
| broker restart | `32114a93` | Socket back at 09:58:12.767, instance `f24780ac` at 13.235. The wake started a turn. |
| late start | `09501848` | Claude started 10:06:20 with an empty launch directory. The adapter connected once the socket opened. The wake started a turn. |
| host | none | `hello` from a hook and from the adapter. |

After each idle wake the screen was searched for an approval dialog or held message: none. Every wake also has its
turn in the log, so none was held (the risk in SL-002 design section 6).

**Side note.** Claude marks the text as from a peer session, and Haiku sometimes declined to do what it asked. The turn still started. A
hint should say "read your inbox", not give an order.

**Supports:** socket path, idle wake, arrival while busy, broker restart, broker starts late, Claude: verified.
