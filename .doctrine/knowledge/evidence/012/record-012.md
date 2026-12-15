**Setup.** 2026-12-15, UTC. pi 1.10.0, `jpi`, flags `-ne -e postal-probe.ts --model llm-gateway/deepseek-flash --thinking off`.
Launches pi-1, pi-2; pi-3 on the host.

| trial | marker | result |
|---|---|---|
| idle | `e078a386`, `89348588` | Both: `before_agent_start` (custom) within 1 ms of the wake, the marker in the first model request, and the turn in the session file. |
| busy | `9feffc77` | Sent 09:45:38 during a 45 s command. First in the fourth model request (09:46:10), after both commands and the reply. The command was not disturbed. |
| broker restart | `23f8387c` | Stopped 09:46:32, opened 09:46:44.190. Instance `a075f3f9` reconnected at .652. The wake started a turn. |
| late start | `3f6c781b` | pi started 09:52:56 with an empty launch directory. Socket opened 09:53:09.546, `hello` at .561. The wake started a turn. |
| host | none | `hello` from the extension on the host path of the socket. |

**Supports:** socket path, idle wake, arrival while busy, broker restart, broker starts late, pi: verified. pi has no hooks, so the
extension's `hello` is the only one.
