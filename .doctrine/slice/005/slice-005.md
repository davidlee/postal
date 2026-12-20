# Mailbox and agent tools

## User Impact

Agents can talk. An agent in Claude Code, Codex or pi, jailed or not, can list its peers in the project, send one a message, read its
inbox, reply and acknowledge. Nothing wakes anyone yet: the human tells an agent to check its mail. The human has no CLI yet: it follows
wakes (DEC-017, DEC-019).

## Context

Step 4 of the v0.1 build order (`docs/brief-v0.1.md` §9), without the human CLI (DEC-017). What exists:

| Piece | State | Source |
|---|---|---|
| Broker | Runs as a user service on the host's database, as the role `postal`. Knows launches, their attachments and conversations. Stores only `launches`. | SL-003, CHR-005, CHR-007 |
| Socket protocol | JSON lines, version 1. Requests: `hello` (adapter or hook) and `report-conversation`. | DEC-007, `protocol/examples/` |
| Client code | `client/`: connection, line framing, main-session rule, conversation report. No tools, no CLI. | SL-003 |
| Launches | Every `claude`, `codex`, `pi`, `jcl`, `jcx` and `jpi` registers, and its harness sees `POSTAL_SOCKET`. The agent's shell sees it blank. | SL-004, DEC-003, DEC-013–015 |
| Harness config | `harness/`: only the blanking of `POSTAL_SOCKET`, installed by hand into 5 homes. No adapter is installed. | DEC-015 |

```
agent ── adapter (MCP: Claude, Codex; extension: pi) ── launch socket ── broker ── postal database
                                                                          (messages, deliveries,
                                                                           acknowledgements, request IDs)
```

## Scope & Objectives

From the brief, §3–§7. A section number below refers to it.

- **Storage (§7).** Messages, deliveries and acknowledgements as immutable rows, with pending mail as a view. Request IDs with their
  results. Directory claims (role, refs, summary). New migrations. Each accepted request is one transaction. Retiring a launch and
  writing its stranded notices is one transaction too.
- **Operations in the broker (§5), DEC-022:** `list-agents`, `self-identify`, `send`, `inbox`, `reply`, `ack` and `status`, on the launch
  socket, with the sender taken from the socket (DEC-001). Retries: the same launch and request ID returns the first result. The same ID
  with other content is refused. `decide` takes a per-request read set (DEC-021). Limits are in DEC-023. `status` has no wake field
  (DEC-020).
- **Addresses (§4):** a launch ID. A send to a retired launch, or to a name now held by another launch, is refused. A send to `human` is
  refused until the CLI exists (DEC-018).
- **Delivery states (§6):** `pending`, `acknowledged`, `stranded`. When a launch retires, each sender of mail it leaves stranded gets a
  stranded notice, quiet for now.
- **Agent tools in the real harnesses (§5):** an MCP server for Claude and Codex, and tools in the pi extension, sharing the client code
  (DEC-024). Each starts when the broker is down or no socket exists, and keeps trying (§4). Its config goes in `harness/`, and
  `docs/install.md` installs it in the 5 homes (DEC-015). Claude and Codex run it from the CHR-010 home install (DEC-016). For Codex that
  includes `required = true` and `env_vars` naming `POSTAL_SOCKET` and `POSTAL_RUN` (SL-004 follow-up).
- **Conversation reports in the real harnesses (DEC-025):** a hook entry point for Claude and Codex and a report from pi's extension,
  so claims (role, refs, summary) apply.
- **Packaging:** none beyond the harness config and the CHR-010 install. The CLI is not in this slice.

## Non-Goals

- Wakes, hints, wake dispatch, turn accounting and the send cap: steps 5 and 6. So is `postal cap` and the admin socket.
- The turn-start notice (DEC-019), and a wake field in `status` (DEC-020).
- The human socket, the human hello, and the `postal` CLI with `queues`, `tail`, `list`, `send`, `inbox`, `reply`, `ack` and `status`: a
  later slice after wakes (DEC-017, DEC-019). With them go the CLI's refusal under `POSTAL_SOCKET`, escaped output and packaging.
- Group and broadcast addresses, and the footer through zmux labels: step 7.
- Mitigating RSK-001 (jailed sender wakes an unjailed agent): it needs wakes. The inbox still shows whether a sender was jailed (§3).
- Changing the registration format or the launchers (DEC-006, DEC-009, DEC-013).
- Emacs and zp front ends, cross-project discovery, history search (§2). Mail to a launch ID of another project is allowed (RV-032 F-14).
- Backups of the database: CHR-009, before daily use.

## Summary

**Done when**, on the host's service broker:

- A `jcl` Claude lists a `jcx` Codex, sends it a question and gets the reply, with the human prompting each to check its mail. The same
  works between every pair of the three harnesses, jailed and unjailed.
- A tool call retried after a broker restart, with the same request ID, sends nothing new. Pending mail survives the restart. This closes
  CHR-007's last check: agents have messaging after a restart of the service, without a restart of their own.
- In each harness, a `self-identify` shows in `list-agents`, and a conversation switch clears it.
- Mail to a launch that retires becomes stranded, and its sender finds the notice in its inbox.
- A jailed agent reaches only its own launch's socket.
- A send to `human` is refused with a visible error.
- Every check passes in postal's gate (POL-001) and in `~/flakes`.

**Risks and assumptions**

- **Size.** Still large after the CLI left (DEC-017): the broker's storage and seven operations, an MCP server and pi tools. A mailbox
  with no tools, or tools with no mailbox, helps nobody, so they stay together. The plan can still phase the broker before the adapters.
- **Codex `required = true`** stops Codex from starting when the adapter is broken (EVD-024). The adapter has to start without a broker or
  a socket, and must be tested that way.
- **Harness config by hand** in 5 homes again (DEC-015), now with MCP entries. IMP-002 (one command to bump pi pins) bears on it.
- **Project identity** is a directory basename (RSK-002), so `list-agents` can show agents of a same-named repository. Accepted.

**Settled by the design run:** the split (DEC-017), the install (DEC-016), the build order (DEC-019), `human` (DEC-018), wake status
(DEC-020), `decide` state (DEC-021), the protocol (DEC-022), limits (DEC-023), the MCP server (DEC-024) and conversation reports (DEC-025).

## Follow-Ups

- Steps 5 and 6: wakes, send cap, hints, coverage.
- The CLI slice (after step 6): human socket, `postal` CLI, `tail`'s source (research X5 leans to in-process fan-out after commit).
- `docs/brief-v0.1.md` §9: revise the build order (CLI after wakes).
- Step 7: group and broadcast, footer.
- CHR-007: close once the restart check above passes.
- CHR-009: back up the `postal` database before daily use.
