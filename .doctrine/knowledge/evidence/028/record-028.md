**Setup.** As in the Codex wake record, `required = true`, 2026-12-15, UTC. After each switch: wait, wake, then prompt.

| switch | wait | early wake | where it went | `SessionStart` |
|---|---|---|---|---|
| `/fork` | 30 s | `78e503f6` | a turn in the old conversation | `fork`, with the prompt |
| `/new` | 30 s | `806b6d37` | a turn in the old conversation | `startup`, with the prompt |
| `/resume` | 30 s | `8b0d4a15` | a turn in the conversation the user had left | `resume`, with the prompt |
| `/new` | 90 s | `fe73af36` | `codex queue` exit 0; no turn in 30 s, nor in the next 60 s; in no session file | `startup`, with the prompt |
| rewind | 30 s | `e22f7cee` | a turn in the same conversation, which a rewind keeps | `resume`, with the woken turn |

After the prompt every wake reached the new conversation. The old conversation's `SessionEnd` comes once it has been idle for
about 60 s (codex-6-newlate: 62 s after the switch).

**Meaning.** The mail is not lost: it stays pending, and the notice at the user's next prompt covers it. But between a switch and that
prompt, the agent the user sees cannot be woken. An early wake can also run an unseen turn in the old conversation, which can read and
acknowledge the mail. The adapter cannot report the switch, because it does not learn its conversation at start-up.

**Supports:** conversation switch, Codex: unsupported between a switch and the next prompt. Mitigation: the pending-mail notice.
