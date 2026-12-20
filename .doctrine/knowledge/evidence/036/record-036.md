**Setup.** 2026-12-20, on the host `Sleipnir`, in SL-005 PHASE-01. The Codex sessions of the hook record, with `spikes/codex/stub.ts` (the server of `spikes/mcp.ts`) as `[mcp_servers.postal]`. Its tool
`postal_probe` returns the `_meta` it received. The values are from the tool output in Codex's session files, not from the model's words.

| conversation | `_meta.threadId` | `session_id` in its hooks |
|---|---|---|
| unjailed | `01a29205-9ab8-73b3-8bc4-f8bde8729ce9` | the same |
| jailed | `01a29206-6226-7540-b0d3-16e5f97b4f93` | the same |
| jailed, after `/new` | `01a29207-4155-7cb3-908c-8b5e68096907` | the same |

**Observed: the other keys of `_meta`.** `callId`, `sessionId` and `windowId` (`<thread>:0`), `itemId`, `progressToken`, and `x-codex-turn-metadata`, an
object with `session_id`, `thread_id`, `turn_id`, `thread_source` (`user` here), `model`, the sandbox settings and the workspace paths. In these
conversations `sessionId` equalled `threadId`.

**Inferred.** `threadId` is the key to read. A sub-agent or a reviewer has its own thread (EVD-027), so its `threadId` should differ from
the main conversation's `session_id`; neither was started here, and whether `sessionId` then differs from `threadId` was not tested.

**Supports:** SL-005 PHASE-01/EX-3; DEC-008, EVD-027.
