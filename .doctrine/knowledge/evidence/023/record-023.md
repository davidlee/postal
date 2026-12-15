**Setup.** 2026-12-15, UTC. codex-cli 0.177.3, `gpt-6-luna`, effort low, `jcx` with Codex's own sandbox off and approvals off, scratch
`CODEX_HOME`. Launches codex-1 to codex-3; codex-12 on the host with Codex's default sandbox and approvals.

| trial | marker | result |
|---|---|---|
| idle | `d48db054`, `ca5cdaa5` | New turn 7.5 s and 7.0 s after the wake. |
| busy | `3f0a8c40` | Sent 10:26:55.797 during a 45 s command. A new turn at 10:27:28.266, 64 ms after the running one ended. |
| broker restart, before a prompt | `dfb28d70` | Adapter `e689985b` back at 10:37:39.845. The wake failed as designed: "the wake names no conversation". |
| broker restart, after a prompt | `4c86f7f4` | New turn 0.8 s after the wake. |
| late start, before a prompt | `585fc1d0` | Codex started with an empty launch directory; its adapter connected once the socket opened. The wake failed as designed. |
| late start, after a prompt | `adfd394c` | New turn 9.3 s after the wake. |
| host | `e8778721` | New turn 9.0 s after the wake. `hello` from the adapter and from hooks. |

**Meaning.** The broker must keep each launch's conversation across its own restart. Otherwise a Codex session cannot be woken until
the user prompts. The stub keeps it only in memory.

**Supports:** socket path, idle wake, arrival while busy, broker restart, broker starts late, Codex: verified.
