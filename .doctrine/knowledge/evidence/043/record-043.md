# EVD-043: Claude Code 2.1.353 in its jail wakes from a post to its inbox socket, before and after its first prompt; the socket closes within 20 ms

**Setup.** 2026-12-21, on the host `Sleipnir`, SL-006 PHASE-01. Claude Code 2.1.353, Haiku 5.5 at low effort, one interactive session in zmx. Confinement: a copy of the
jail script that `jcl` runs, with an empty jail home and the mounts of SL-002's probes; its command line was otherwise unchanged. Flags: `--dangerously-skip-permissions`, as
`jcl` passes, `--strict-mcp-config` with `spikes/claude/mcp.json`, `--settings spikes/claude/settings.json`. `CLAUDE_CONFIG_DIR` was the scratch home of SL-002, logged in.
No development channel. The MCP server `spikes/claude/stub.ts`, inside the jail, made each post: the `auth` line with the session's token, then the `user` line. The
text was `[postal:ID] ` and the hint of DEC-032, word for word.

**Observed.** Times are UTC. "Close" is from the start of the connection to the socket's `close` event, without an error and with an empty reply.

| wake | session before it | sent | close | `UserPromptSubmit` with the marker | end of the turn (`Stop`) |
|---|---|---|---|---|---|
| `b826b553` | idle, no prompt yet | 02:46:11.643 | 16 ms | 02:46:11.710, prompt ID `...bef25a9e` | 02:46:18.566 |
| `443fcffe` | idle, after one prompt | 02:46:25.554 | 8 ms | 02:46:25.611, prompt ID `...a62b1904` | 02:46:28.617 |
| `7d5d6f2a` | idle, after a wake | 02:46:31.696 | 9 ms | 02:46:31.756, prompt ID `...2b30af9d` | 02:46:33.473 |

Each wake had a new prompt ID, and the model answered it. The transcript has one entry for each, with the same prompt ID, version 2.1.353, `isMeta: true` and
an origin of kind `peer` with `selfSent: true`. The closes are far below the adapter's limit of 5 s.

**What the model made of it.** The probe has no `postal_inbox` tool. The model looked for it, said that it was missing, and did nothing else. Claude's own
frame around the text is the one in EVD-041.

**Not shown.** One session, and the text began with a marker that the real hint does not have. A wake during a turn and after `/resume` were not run. The jail was a copy, not
`jcl` itself.

**Supports:** SL-006 PHASE-01/EX-2; EVD-041 for the unjailed case.
