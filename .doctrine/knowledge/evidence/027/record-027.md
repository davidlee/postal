**Setup.** As in the Codex wake record, 2026-12-15, UTC. The planned rule: `SessionStart` or `UserPromptSubmit`, no `agent_id`, and a
non-null `transcript_path`.

| background work | events on the launch socket | planned rule | own adapter |
|---|---|---|---|
| sub-agent (codex-2, 10:36) | `SubagentStart` and `SubagentStop`, with `agent_id` | rejects | yes, `c695cba9`, when it called `postal_probe`; it outlived the sub-agent |
| `/review` (codex-8, 11:05) | `UserPromptSubmit`, no `Stop` | **accepts** | yes, `ac23a1aa`, when it called `postal_probe`; gone after the review |
| memories (codex-9, 11:07) | `SessionStart`, `UserPromptSubmit`, `transcript_path` null | rejects | none |

**What the planned rule breaks** (codex-10). Notice `81ee6794` was queued before `/review`. The reviewer's hook took it and reported it
written. It is only in the reviewer's session file, and the main conversation answered `none` when asked about mail.

**Corrected rule** (codex-11): `transcript_path` must also contain `session_id`. The reviewer's event was rejected. Notice `b4d05ed3`
waited for the main conversation's next turn, and the model named its sender. Checked against every event then in the log: the two
`/review` turns are the only ones that it adds to the rejected, and all 166 others marked main still pass.

**Not shown.** Other internal Codex threads, such as automatic approval review, were not started.

**Meaning for the adapter choice.** A sub-agent's or reviewer's adapter is the newest while it lives. A wake through a sub-agent's adapter
(`4c86f7f4`) still reached the main conversation, because the wake names the conversation (DEC-004). A tool call carries its own
`threadId` in `_meta`, so the broker can tell who called.

**Supports:** main session, Codex: verified with the corrected rule.
