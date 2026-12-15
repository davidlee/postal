**Setup.** As in the Claude wake record, launch claude-2, 2026-12-15, UTC. After each switch: wait 30 s, wake, then prompt.

| switch | `SessionEnd` | `SessionStart` | early wake, session |
|---|---|---|---|
| `/branch` | 10:07:35.577 `resume` | 10:07:35.628 `fork` | `68752c37`, the branch |
| `/clear` | 10:08:11.018 `clear` | 10:08:11.074 `clear` | `c60f85be`, the new one |
| `/resume` | 10:08:49.187 `resume` | 10:08:49.238 `resume` | `c363feef`, the resumed one |

One adapter connection (instance `de9bbd12`) served all of them. The wake goes to the session's inbox, so it reaches whatever
conversation is open.

**Supports:** attachment replacement, conversation switch, Claude: verified. Old adapter reconnecting does not arise in Claude.
