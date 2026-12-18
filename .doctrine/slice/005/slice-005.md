# Mailbox, CLI and agent tools

## User Impact

The first version of postal that is useful. An agent in Claude Code, Codex or pi, jailed or not, can list its peers in the project, send
one a message, read its inbox, reply and acknowledge. The human can do the same from a shell, as `human`, and watch the mail with
`postal queues` and `postal tail`. Nothing wakes anyone yet: the human tells an agent to check its mail (the brief's release contract,
without wakes).

## Context

Step 4 of the v0.1 build order (`docs/brief-v0.1.md` §9). What exists:

| Piece | State | Source |
|---|---|---|
| Broker | Runs as a user service on the host's database, as the role `postal`. Knows launches, their attachments and conversations. Stores only `launches`. | SL-003, CHR-005, CHR-007 |
| Socket protocol | JSON lines, version 1. Requests: `hello` (adapter or hook) and `report-conversation`. | DEC-007, `protocol/examples/` |
| Client code | `client/`: connection, line framing, main-session rule, conversation report. No tools, no CLI. | SL-003 |
| Launches | Every `claude`, `codex`, `pi`, `jcl`, `jcx` and `jpi` registers, and its harness sees `POSTAL_SOCKET`. The agent's shell sees it blank. | SL-004, DEC-003, DEC-013–015 |
| Harness config | `harness/`: only the blanking of `POSTAL_SOCKET`, installed by hand into 5 homes. No adapter is installed. | DEC-015 |

The brief orders the work inside step 4: send, inbox, reply and ack first; then `queues` and `tail`; then the agent tools in the real
harnesses.

```
agent ── adapter (MCP: Claude, Codex; extension: pi) ── launch socket ──┐
human ── postal CLI ─────────────────────────────────── human socket ───┼── broker ── postal database
                                                                         │      (messages, deliveries,
                                                                         │       acknowledgements, request IDs)
```

## Scope & Objectives

From the brief, §3–§7. A section number below refers to it.

- **Storage (§7).** Messages, deliveries and acknowledgements as immutable rows, with pending mail as a view. Request IDs with their
  results. Directory claims (role, refs, summary). New migrations. Each accepted request is one transaction. Retiring a launch and
  writing its stranded notices is one transaction too.
- **Operations in the broker (§5):** `list-agents`, `self-identify`, `send`, `inbox`, `reply`, `ack` and `status`, on the launch socket,
  with the sender taken from the socket (DEC-001). Retries: the same launch and request ID returns the first result. The same ID with
  other content is refused.
- **Addresses (§4):** a launch ID, and `human`. A send to a retired launch, or to a name now held by another launch, is refused.
- **Delivery states (§6):** `pending`, `acknowledged`, `stranded`. When a launch retires, each sender of mail it leaves stranded gets a
  stranded notice, quiet for now.
- **Human socket and CLI (§3, §5):** a human socket, never bound into a jail, and a `postal` command. `queues` and `tail` first, then
  `list`, `send`, `inbox`, `reply`, `ack` and `status` as `human`. The CLI refuses to run while `POSTAL_SOCKET` is set, even when it is
  blank. A bare name means the launch that has it now. Output follows zmux CON-005: one record per line, JSON behind a flag. Agent text
  is escaped and cut to length wherever it is shown.
- **Agent tools in the real harnesses (§5):** an MCP server for Claude and Codex, and tools in the pi extension, sharing the client code.
  Each starts when the broker is down or no socket exists, and keeps trying (§4). Its config goes in `harness/`, and `docs/install.md`
  installs it in the 5 homes (DEC-015). For Codex that includes `required = true` and `env_vars` naming `POSTAL_SOCKET` and `POSTAL_RUN`
  (SL-004 follow-up).
- **Packaging:** the CLI and the MCP server in postal's flake, on the host's PATH and in the three agent jails (`~/flakes`).

## Non-Goals

- Wakes, hints, wake dispatch, turn accounting and the send cap: steps 5 and 6. So is `postal cap` and the admin socket.
- Group and broadcast addresses, and the footer through zmux labels: step 7.
- Mitigating RSK-001 (jailed sender wakes an unjailed agent): it needs wakes. The inbox still shows whether a sender was jailed (§3).
- Changing the registration format or the launchers (DEC-006, DEC-009, DEC-013).
- Emacs and zp front ends, cross-project mail, history search (§2).
- Backups of the database: CHR-009, before daily use.

## Summary

**Done when**, on the host's service broker:

- A `jcl` Claude lists a `jcx` Codex, sends it a question and gets the reply, with the human prompting each to check its mail. The same
  works between every pair of the three harnesses, jailed and unjailed.
- The human sends to an agent by its bare name and reads its reply, from `postal inbox`. `postal queues` and `postal tail` show the
  exchange as it happens, and acknowledge nothing.
- A tool call retried after a broker restart, with the same request ID, sends nothing new. Pending mail survives the restart. This closes
  CHR-007's last check: agents have messaging after a restart of the service, without a restart of their own.
- Mail to a launch that retires becomes stranded, and its sender finds the notice in its inbox.
- The CLI refuses to run in an agent's shell. A jailed agent reaches only its own launch's socket.
- Agent text shows escaped in the CLI.
- Every check passes in postal's gate (POL-001) and in `~/flakes`.

**Risks and assumptions**

- **Size.** This is the largest step. It is one slice because it is useful only whole: a mailbox with no tools, or tools with no
  mailbox, helps nobody. The design should test that, and split it if a clean seam appears (broker and CLI, then adapters).
- **Codex `required = true`** stops Codex from starting when the adapter is broken (EVD-024). The adapter has to start without a broker or
  a socket, and must be tested that way.
- **Harness config by hand** in 5 homes again (DEC-015), now with MCP entries. IMP-002 (one command to bump pi pins) bears on it.
- **Project identity** is a directory basename (RSK-002), so `list-agents` can show agents of a same-named repository. Accepted.

**Open questions for the design**

1. **Turn-start notice.** §6 has each adapter mention pending mail at the start of a turn. It is useful without wakes, but its coverage
   rules belong to the wake machinery. In this slice, or in step 6?
2. **Wake status in `status` and `queues`.** Before step 5 every wake is in effect `quiet`. Leave the field out, or store `quiet` now so
   the schema does not change later?
3. **Tail's source.** In-process fan-out from the one writer, or PostgreSQL `LISTEN` (it needs its own connection, `docs/development.md`).
4. **How the MCP server reaches the jails.** A package in the jail's tools, or a path mounted from the host.
5. **Message limits.** Body size, refs and summary lengths, and what the protocol's 1 MiB line limit leaves.

## Follow-Ups

- Steps 5 and 6: wakes, send cap, hints, coverage.
- Step 7: group and broadcast, footer.
- CHR-007: close once the restart check above passes.
- CHR-009: back up the `postal` database before daily use.
