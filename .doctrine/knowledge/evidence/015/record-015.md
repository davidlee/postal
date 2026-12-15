**Setup.** pi 1.10.0, `jpi`, launch pi-2, 2026-12-15, UTC. After each switch: wait 30 s, wake with no prompt, then prompt.

| switch | old closed | new `hello` | early wake, session |
|---|---|---|---|
| `/fork` | 09:53:30.998 | 09:53:31.039, `043d40ed` | `2b2ac1d5`, the fork |
| `/new` | 09:54:07.552 | 09:54:07.585, `a244cfa2` | `9d205bcb`, the new one |
| `/resume` | 09:54:45.017 | 09:54:45.044, `85b698fa` | `527a7580`, the resumed one |

All instances run in one process, so they share its start time. `instance` tells them apart.

**Supports:** attachment replacement, conversation switch, pi: verified. Old adapter reconnecting does not arise in pi.
