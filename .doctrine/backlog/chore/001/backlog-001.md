# CHR-001: Harness spike round: idle wake per harness before v0.1 build

Raised from RV-001 F-9 and F-4. Do this early, before the persistence and vertical slices
(brief-v0.1 §6 step 1).

For each harness, as a recipient and from a jail where relevant, establish:

- **Claude.** Do custom channels (`--dangerously-load-development-channels`) start an idle turn
  on a personal account? Also probe a Stop hook that waits for mail and returns
  `decision: block`. Note its effect on the zmx `state` label and the hook timeout.
- **Codex.** Does `codex queue --thread` start an idle turn in a `--no-daemon` TUI? Which process
  runs it, against which `CODEX_HOME`, and from where: the host, or the in-jail stdio MCP server?
- **pi.** Does `sendMessage` with `triggerTurn` start an idle turn? Does it steer a busy turn?
  Check under jpi (v0.1 supports jpi only; pox deferred, RV-001 F-11).
- **For all three:** does a hook report a conversation switch (`/resume`, `/clear`, or the
  equivalent) with the new conversation ID? DEC-001 depends on it to clear conversation claims.
  Also: identity in the end hook, whether an Esc interrupt fires an end event
  (RV-001 F-5), and whether the sandbox or jail can reach the endpoint.

Record each result as evidence: versions, flags, confinement, turn evidence.

**Fallback if Claude's spike fails.** Use a PTY wake for unjailed host Claude only, as zmux
RFC-001 allowed, and keep it out of jails (R6). Otherwise relax the release gate for Claude as
recipient. Decide after the spike.

**Related:** RV-001 (F-4, F-5, F-9), RFC-001, zmux RFC-001 (Next #1).
