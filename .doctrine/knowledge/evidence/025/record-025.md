**Setup.** As in the Codex wake record, launches codex-1, codex-2 and codex-4, 2026-12-15, UTC. Hook timeout 3 s, deliberate stall 5 s.

| stall | marker | result |
|---|---|---|
| none | `97c81123` | In the session file as a `developer` message of kind `hooks.additional_context`. |
| before | `2d819395` | "Hook failed: hook timed out after 3s", no result logged. The next plain prompt got the notice, once. |
| after | `2996edcc`, `b4ac7772` | Reported `written`, then cut off. Neither marker is in the session file as a notice. |

**Does it reach the model?** At first this looked like a failure: asked to quote the notice, the model said that it saw none
(`97c81123`) or that it would not quote hidden instructions (`94d159bd`), and it ignored `6b6f4292`. Three later checks show that it arrives:

- `db82c243`, a long notice: the request grew by 676 input tokens, against 18 for the turns before and after it.
- `4828dc36`, "You have 1 unread postal message from kim": asked who the newest message was from, the model answered `kim`.
- `bd16dbc5`, a notice to call `postal_probe`, under the prompt "What is two plus two?": the model called it, then answered.

**Meaning.** As for Claude: DEC-002 holds if the hook exits at once after it reports. The notice should name the mail and the tool to
call.

**Supports:** pending-mail notice, Codex: verified.
