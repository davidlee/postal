**Setup.** As in the Claude wake record, launch claude-2, 2026-12-15, UTC. The prompt asked for one sub-agent that calls `postal_probe`.

- 10:06:42.321 `SubagentStart`, `agent_id` `a297826c`. No `SessionStart` or `UserPromptSubmit` came from it.
- 10:06:44.120 `postal_probe` arrived on the session's existing adapter connection. No new adapter `hello`.
- 10:06:45.438 `UserPromptSubmit` in the main session, text `<task-notification>`, with a new `prompt_id`. The user did not type it, but it is
  a turn of the conversation the user sees, so it may carry a notice and count as a turn.
- After most turns, a background helper fires `SubagentStop` with an `agent_id` and no `SubagentStart`. `isMain` rejects it.

**Supports:** main session, Claude: verified, where "main" means the main conversation's turns, not only typed prompts.
