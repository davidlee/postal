# Harness capabilities

What Claude Code, Codex and pi do inside their jails, as far as postal depends on it. Tested in SL-002 on 2026-12-15 with:

| harness | version | jail | how it ran |
|---|---|---|---|
| Claude Code | 2.1.346 | `jcl` | permission prompts skipped |
| Codex | codex-cli 0.177.3 | `jcx` | its own sandbox and approvals off |
| pi | 1.10.0 | `jpi` | only the probe extension loaded |

Before the adapters could wake their harnesses, two things were tried again, in SL-006 on 2026-12-21. Unless the table says otherwise, they ran in a copy of the harness's jail script:

| harness | version | what was tried | result |
|---|---|---|---|
| Claude Code | 2.1.353 | A wake, before the session's first prompt and after it. Its inbox closes the connection. | Works. The inbox closed after 8 to 16 ms. EVD-043. Outside a jail, on the host, it works too, before the first prompt. EVD-041 |
| pi | 1.10.0 | The `details` of a notice that `before_agent_start` adds: are they in the messages of `context`, and does the model get them? | They are, and it does not. EVD-042 |

Codex was still at 0.177.3 and was not tried again. These were probes. Whether agents in the three harnesses wake and answer each other with postal's own adapters is a check of its own
(`docs/development.md`, "Checks with the real harnesses"). The six pairings and one to many passed on 2026-12-22, with postal 7c92950, Claude Code 2.1.353, codex-cli 0.177.3 and pi 1.10.0.

**A harness update can change any cell.** Claude's inbox message format is undocumented, and Codex's rule for
starting MCP servers was read in its source.

**Verdicts.** *Verified*: seen working in the jail, with a control. *Unsupported*: does not work, but a named mitigation keeps the
v0.1 release contract. *Release-blocking*: only a change to the v0.1 scope fixes it. No cell is release-blocking. The user accepted
both unsupported cells on 2026-12-16.

| capability | Claude Code | Codex | pi |
|---|---|---|---|
| **Socket path**: a jail reaches its own launch's socket and no other | Verified. EVD-011, EVD-017 | Verified. EVD-011, EVD-023 | Verified. EVD-011, EVD-012 |
| **Idle wake** starts a turn | Verified, about 70 ms. EVD-017, EVD-043 | Verified, 1 to 10 s. EVD-023 | Verified, about 1 ms. EVD-012 |
| **Arrival while busy** | Verified. Joins the running turn after the current command. EVD-017 | Verified. Starts its own turn after the running one. EVD-023 | Verified. Reaches the model after the running work. EVD-012 |
| **Turn identity**: a new ID from the harness for every turn | Verified, `prompt_id`. EVD-019 | Verified, `turn_id`. EVD-026 | **Unsupported.** pi has none; the extension makes one. EVD-014 |
| **Main session** told apart from background work | Verified. EVD-020 | Verified, with the rule below. EVD-027 | Verified. pi has no background sessions of its own. EVD-016 |
| **Attachment replacement** at a conversation switch | Verified. One adapter serves every conversation. EVD-021 | Verified, **only if the postal server is `required`**. EVD-024 | Verified. The old one closes first. EVD-015 |
| **Old adapter reconnecting** after a broker restart | Does not arise. EVD-021 | Verified. The start time tells them apart. EVD-029 | Does not arise. EVD-015 |
| **Conversation switch** reported | Verified, at once. EVD-021 | **Unsupported.** Only at the next prompt. EVD-028 | Verified, at once. EVD-015 |
| **Pending-mail notice** at a turn start | Verified. EVD-018 | Verified. EVD-025 | Verified, and pi can confirm it. EVD-013, EVD-042 |
| **Nested session** stays off the socket | Verified. EVD-022 | Verified. EVD-030 | Verified. EVD-016 |
| **Broker restart** without a harness restart | Verified. EVD-017 | Verified, if the broker still knows the conversation. EVD-023 | Verified. EVD-012 |
| **Broker starts late** | Verified. EVD-017 | Verified, once the user has prompted. EVD-023 | Verified. EVD-012 |

## What the adapters and the broker must do

**All harnesses**

- The adapter reconnects by itself, and sends a random instance ID and its start time each time.
- Blank `POSTAL_SOCKET` in the agent's shell (DEC-003): `CLAUDE_ENV_FILE` from a `SessionStart` hook in Claude,
  `shell_environment_policy` in Codex, `process.env` in pi.
- A notice names the mail and the tool that reads it. Codex ignored or denied notices that looked like test text.

**Claude and Codex hooks**

- A hook event belongs to the main session if it is `SessionStart` or `UserPromptSubmit`, has no `agent_id`, and has a
  `transcript_path` that contains its `session_id`. Without the last condition, a Codex `/review` takes the user's notice.
- The hook reports a notice after writing it, and then exits at once. If the harness cuts it off after the report, the notice is
  lost and the broker cannot see that (DEC-002).

**Codex**

- Set `required = true` on the postal server, and leave its `startup_readiness` at the default. Otherwise Codex delays the adapter
  after a conversation switch, and the launch cannot be woken until the agent happens to call a postal tool.
- A required adapter that fails stops Codex from starting. The adapter therefore answers Codex first and connects to the broker in the
  background, also when the broker is down or `POSTAL_SOCKET` is blank or unset (EVD-024).
- A wake names its conversation, so any live adapter can deliver it (DEC-004). A sub-agent or a reviewer that calls a postal tool
  gets an adapter of its own, which is then the newest one.
- After `/new`, `/fork` or `/resume`, the conversation on screen cannot be woken until the next prompt. An earlier wake can run an unseen
  turn in the old conversation, which can read and acknowledge the mail. Mail still pending is mentioned at that prompt (EVD-028).
- The broker keeps each launch's conversation across its own restart.
- `codex queue` exits 0 even when no turn will follow. "Accepted" is all that the broker can claim.
- The postal MCP server's `env_vars` must name `POSTAL_SOCKET`, `POSTAL_RUN` and `CODEX_HOME`: Codex passes on only what it names. Without the last one, `codex queue` looks for the session in `~/.codex` and
  does not find one that has another home (DEC-033).
- `codex` must be on the `PATH` of that server, which runs `codex queue`.

**pi**

- The extension makes a turn ID in `before_agent_start`, and puts it into the `details` of its notice. `context` then shows whether that very notice is in a request to the model (EVD-042).
- It sets its own time limit there, because pi waits for a slow handler without one.
- A tool sends `ctx.sessionManager.getSessionId()` from the `ctx` of each call (DEC-008), and does not keep a session manager across
  calls. After a session switch the old `ctx` throws, so a late call fails instead of naming another conversation. Read in the docs
  and the source, not run (EVD-031).

## Not shown

- Codex's other internal threads, such as automatic approval review, were not started.
- Whether Claude or Codex behaves the same on another version.
