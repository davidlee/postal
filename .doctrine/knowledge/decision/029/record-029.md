The user agreed on 2026-12-21, in the SL-006 design (inq-8).

1. **`report-turn {conversation, turn}`** sets the conversation and the turn in one transaction, and a new turn starts a new count of sends. Its answer has the number of pending deliveries and the IDs of up to 100. It marks nothing as seen.
2. The adapter gives the agent the notice, in postal's own words only.
3. **`report-notice {deliveries}`** marks exactly those as seen. A `waiting` wake among them becomes `unneeded`.

- **Claude and Codex.** The hook sends both at a prompt, with `prompt_id` or `turn_id` as the turn. It reports the notice right after printing it, and exits at once. At a session start it still sends `report-conversation`.
- **pi.** The extension makes a UUID in `before_agent_start`, and reports the notice once it is in a model request.
- **Limits.** Each waits at most 1 s for the broker. Then the turn starts without a notice.
- **Earlier runs** get `old-run`, as for `report-conversation`.
- **A hook that fails after printing** leaves the mail unseen, so the agent may get one extra wake.