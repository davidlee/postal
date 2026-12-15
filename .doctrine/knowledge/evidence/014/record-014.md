**Setup.** pi 1.10.0, `jpi`, launches pi-1 and pi-2, 2026-12-15, UTC. The extension logged the field names of every `before_agent_start`:
15 prompted turns and 7 woken ones, with the same fields each time. They included a turn after `/tree` (rewind) and one after `/fork`.

`/tree` kept the session ID, the extension instance and its connection, and fired `session_tree`. `/fork` gave a new session ID.

**Mitigation.** `before_agent_start` fires once at the start of every run, prompted or woken, also after a rewind or fork. The
extension makes an ID there. `agent_settled` marks the end, also after an abort (EVD-004).

**Supports:** turn identity, pi: unsupported, with that mitigation.
