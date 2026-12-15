**Setup.** As in the Codex wake record, launches codex-6-*, 2026-12-15, UTC. Last eight characters of each ID:

| turn | `turn_id` | session |
|---|---|---|
| before the rewind | `f3a56e11` | `d39fdce6` |
| after the rewind, woken, then typed | `72db0882`, `02db572e` | `d39fdce6` |
| before `/fork` | `bf7fdb62` | `b58a85c9` |
| after `/fork`, typed, then woken | `efbcb600`, `7eda3ff0` | `58996380` |
| after `/new`, typed, then woken | `1bafd889`, `b815fd16` | `6bec4c30` |
| after `/resume`, typed, then woken | `bb55b5f9`, `a223485a` | `63abe6df` |

A rewind keeps the session ID, and fires `SessionEnd` at once and `SessionStart` (`resume`) with the next turn.

**Supports:** turn identity, Codex: verified.
