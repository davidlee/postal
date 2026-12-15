**Setup.** As in the Claude wake record, launch claude-2, 2026-12-15, UTC. Last eight characters of each ID:

| turn | `prompt_id` | session |
|---|---|---|
| before the rewind | `3eb21d7f` | `b73cf95f` |
| after `/rewind` to before that prompt | `d45dbbe1` | `b73cf95f` |
| after `/branch`, woken, then typed | `aee9928b`, `b4f7f258` | `507e51c2` |
| after `/clear`, woken, then typed | `7cbac38b`, `31561dbd` | `5f36f4f0` |
| after `/resume`, woken, then typed | `d6abafc3`, `c18c197a` | `507e51c2` |

`/rewind` fires no hook and keeps the session ID. `SessionStart` and `SessionEnd` at a switch carry a `prompt_id` that belongs to no turn.
Only `UserPromptSubmit` starts one.

**Supports:** turn identity, Claude: verified.
