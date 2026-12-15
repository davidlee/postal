**Setup.** As in the Claude wake record, launch claude-1, 2026-12-15, UTC. Hook timeout 3 s, deliberate stall 5 s.

| stall | marker | result |
|---|---|---|
| none | `18937de4` | Attachment `hook_additional_context`, hook event `UserPromptSubmit`. The reply quoted it. |
| before | `963d4a1d` | `hook_cancelled` after 3,004 ms, no result logged. The next plain prompt got the notice, once, and the model gave its code word. |
| after | `8cd8a0e1` | Reported `written`, then `hook_cancelled` after 3,005 ms. The marker is nowhere in the session file, and the model did not know the code word, also not in the next turn. |

**Meaning.** DEC-002 holds with its condition, "well inside its time limit". The broker cannot see the `after` case, so the hook must
exit at once after it reports. The mail itself is not lost: it stays pending, and the next turn start can mention it again if the
broker counts unread mail, not notices.

**Supports:** pending-mail notice, Claude: verified.
