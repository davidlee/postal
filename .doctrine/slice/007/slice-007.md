# Human CLI

## User Impact

The human sees and joins the mail from a shell. `postal queues` shows who has mail waiting, for how long, and whether the wake worked. `postal tail` follows
messages, acknowledgements, wakes and launches as they happen. The human can write to an agent and read its answers, and an agent can write to `human`: a desktop notification
says it has arrived. `postal thread` shows one session's messages and their answers in time order.
`postal cap` changes the send cap of a session that runs. Today each of these needs the broker's log, SQL or a restart.

## Context

The CLI stands between steps 6 and 7 of the v0.1 build order (`docs/brief-v0.1.md` §9). DEC-017 moved it out of the mailbox slice (SL-005), and DEC-019 put it after
wakes (SL-006). Both are done and installed.

```
human ─── postal queues, tail, send … ── human socket ──┐
                                                         ├── broker ── PostgreSQL
operator ─ postal cap ────────────────── admin socket ──┘
agents ── adapters ───────────────────── launch sockets ─┘   (exists)
```

| Piece | State | Source |
|---|---|---|
| Client code | Connection, protocol, retries and the text of an inbox, shared by the adapters. Plain TypeScript on Node 24, no runtime dependencies. | `client/`, SL-005 |
| Sockets | One for each launch. No human or admin socket. | `broker/socket-server.lisp`, SL-003 |
| Mail to `human` | Parsed, then refused with `human-unavailable` | `broker/core/mail.lisp`, DEC-018 |
| Storage | A sender and a recipient must be a launch: foreign keys to `launches`. So `human` cannot have mail yet. | `broker/migrations/0002-mailbox.sql` |
| Cap | `launches.send_cap`, set at launch only | DEC-030, DEC-031 |
| What `tail` shows | The broker logs each fact as it happens. No client can follow them. | `broker/broker.lisp` |

## Scope & Objectives

In this order, so that the slice can be split after the first part. A section number refers to the brief.

1. **See the mail.** The human socket and its hello; the `postal` program; `queues` and `tail` (§5). They cover all projects unless one is named, and change
   nothing: no acknowledgement, no wake is marked as seen. `tail` is a live view that can miss events. It filters by `--to` and `--from`.
2. **Take part as `human`.** `list`, `send`, `inbox`, `reply`, `ack`, `status`. A bare name is accepted as well as a launch ID (§4). The human's mailbox opens, which ends the refusal of
   DEC-018. Mail to `human` is always quiet, and the human has no send cap (§4, §6).
   - **Notification.** Mail to `human` raises `notify-send -u critical` on the host. This is the human's main need from the slice. The broker calls
     `/run/current-system/sw/bin/notify-send` (the human's choice, 2026-12-22): its service has the session bus but no `PATH`.
   - **Thread view.** A session's messages and the answers to them, in time order, unless that proves very costly.
   - **IDs.** Commands that take a message ID accept a unique prefix, as git does; output shows a short form.
   - **Bare names** resolve across projects. A name held in more than one project is refused, with the candidates listed; `project/name` chooses.
   - **Body** is an argument. The shell's own editor binding (zsh `C-x C-e`) covers long text.
3. **Change a cap.** The admin socket, and `postal cap` to show or set the cap of a running session. It has no other use (DEC-006).

For all of it:

- **Refusal inside an agent session (§3, DEC-003).** The CLI does not run when `POSTAL_SOCKET` is set, blank included.
- **Isolation (ADR-001).** Neither socket is ever mounted in a jail, and neither a launch's socket nor the human's can change a cap.
- **Safe output (§5, zmux CON-005).** One record per line, fields in a stable order, diagnostics on stderr, JSON only behind a flag. Text from agents is escaped and
  shortened wherever it is shown.
- **Packaging.** The CLI on the host's `PATH` through `~/flakes`, with completion of names in zsh. It is not installed in jails (DEC-016).
- **Fault checks (§8)** that name the CLI, the human or the admin socket.

## Non-Goals

- Group and broadcast addresses, and the footer: step 7.
- IMP-004, checking a send whose answer was lost. The human's own list of sent mail is not a substitute, because agents do not use the CLI.
- RSK-001, a jailed agent that wakes an unjailed one. It is looked at again after this slice.
- Letting agents use the CLI (§3), and an interactive or full-screen interface.
- A dependable event log: `tail` is not one to build on.
- Front ends for Emacs or zp (§2).

## Summary

**Done when**, on the host's service broker:

- `queues` and `tail` show an exchange between two real agents, its wakes included, and the database is the same as without them.
- The human sends to an idle agent by name, the agent wakes and replies, and the human reads and acknowledges the reply. An agent's own message to `human` arrives too.
- An agent's message to `human` raises a critical desktop notification.
- `postal thread` shows an exchange with an agent in time order.
- `postal cap` raises the cap of a running session, and its next sends follow the new cap.
- Every command refuses to run with `POSTAL_SOCKET` set, also blank. From a jail neither new socket can be reached.
- A message with newlines and terminal escapes is one safe line in `queues` and `tail`.
- Every check passes in postal's gate (POL-001) and in `~/flakes`, and `docs/install.md` covers the CLI.

**Risks and assumptions**

- **A slow `tail` must not hold up the broker.** It is the first client that gets a stream instead of answers. The broker writes from the connection's own
  thread, so a reader that stops has to lose events or its connection, never delay mail.
- **Size.** Two sockets, ten commands, a notification and a schema change. Kept as one slice by the human's choice (2026-12-22).
- **The gate's time.** 23 of its 30 s are used.
- **Unjailed agents can still open both sockets** (§3). The refusal prevents mix-ups, not impersonation. So a message from `human` is never an approval.
- **Assumption:** a shell that the human opens has no `POSTAL_SOCKET`, also inside a zmx session, because only the launcher sets it for its harness.

**Open questions for design**

1. How is `human` stored, when a sender and a recipient must be launches? Is there one mailbox for all projects, or one for each?
2. Does a message from `human` wake its recipient, and which kind is the reply to it? The brief makes only mail *to* `human` quiet.
3. How does `tail` get its events, and what happens to a reader that does not keep up? Where does "recent history" come from, when only the tables outlive a restart?
4. Which project does a bare name belong to, when `queues` covers all of them?
5. Does the human socket speak the launch protocol with another hello, or one of its own?
6. Who raises the notification: the broker (a user service, so it needs the session's display and D-Bus), or a CLI process that the human leaves running?
7. Does a cap set by `postal cap` last when the harness is started again in the same launch? Today each start reads `POSTAL_SEND_CAP` again.

## Follow-Ups

- Step 7: group and broadcast addressing, and the footer.
- RSK-001, now that wakes are in daily use.
- IMP-004.
- `tail` may move to a chore of its own if its stream (a list of subscribers, a bound on each, history from the tables) proves to be more than a session's work.
