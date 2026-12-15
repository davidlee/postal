# Postal v0.1 · Release specification

15 December 2026 · Local Linux deployment

This is the only source for v0.1 scope. [brief-v0.2.md](brief-v0.2.md) is the next target, and
[brief-full.md](brief-full.md) is the design record (its Q numbers are cited here). R numbers are the requirements in zmux
RFC-001. Other references (DEC, CON, EVD, RSK, CHR, RV) are doctrine records in this repository: `doctrine show <id>`.

## 1. Release contract

An agent in a supervised Claude Code, Codex or pi session can find a specific peer, send it a question and get a reply,
from inside or outside a jail. The human never copies text between terminals, and can watch the mail from a shell.

The uses that set priorities:

1. A Claude or Codex session owns a piece of work, and asks the other, or pi, to review it or collaborate on it.
2. A Claude orchestrator directs several pi orchestrators.

**Terms.** A *launch* is one zmx session instance. A *wake* starts a turn in an idle session without typing into its
terminal. A *delivery* is one message to one recipient.

## 2. Scope

| In v0.1 | Not in v0.1 |
|---|---|
| Direct messages, replies and acknowledgements | Global event journal, replay, pgrx, harness observations |
| Quiet group and broadcast messages | Waking a group |
| Wake for all three harnesses | Waking by terminal input |
| A fixed cap on sends per turn | Credits and allowance requests |
| Discovery within one project | Cross-project links, historical search |
| Shell CLI for the human | Emacs and zp front ends (a cut to R9) |
| pi under jpi | pi under pox (zmux IMP-011) |
| Addressing by launch | Guards that bounce mail when the recipient's declarations change (DEC-001) |

## 3. Components and trust

```
 agent ── adapter ── launch socket ──┐
 (one socket per launch)             │
 human ── CLI ────── human socket ───┼── broker ── PostgreSQL
 (host only)                         │
 launcher, operator ─ admin socket ──┘
 (host only)
```

| Component | Language | Responsibility |
|---|---|---|
| Broker, a user service on the host | Common Lisp (SBCL) | Identity, directory, routing, send cap, transactions, wake requests |
| Adapters: an MCP server for Claude and Codex, an extension for pi | TypeScript | Agent tools, wake, turn and conversation reports |
| CLI | TypeScript, sharing the adapters' client code | Human access |
| PostgreSQL | SQL | Messages, deliveries, acknowledgements |

**Identity (DEC-001).** Each launch has its own socket, bound into that launch's jail and no other. The socket is the
identity. No client supplies a sender, and nothing comes from the environment. The human socket and the admin socket are
never bound into a jail. The human socket proves "not a jail", not human authorship, so a message from `human` is never an
approval.

**Boundary (R6).** A jailed agent can send and receive messages. Postal gives it no other access to the host: no session
control, terminal input, configuration writes, transcripts or SQL. Peer text is untrusted, and the inbox shows whether the
sender was jailed. Keep secrets out of messages.

**Agents use tools, not the CLI.** Codex's sandboxed shell reaches the socket only when its network access is on. Its MCP
server always can (EVD-006).

**Accepted risks.** A jailed agent can wake an unjailed one, and its text then enters a session with host tools (RSK-001).
The second use above relies on this. Unrelated repositories with the same directory name share a project (RSK-002).

## 4. Addressing

A sender picks a launch from discovery and sends to it by name. The broker resolves the name to the launch ID
`NAME@PID-CREATED` when it accepts the message, and stores that ID. Mail never moves to another launch, and a reused name
inherits nothing.

| Launch state | Behaviour |
|---|---|
| Connected | Listed. Mail is queued, and wakes the agent unless quiet. |
| Disconnected | Hidden from the default list. Mail is queued. On reconnect the agent gets one hint for mail that has had no wake attempt. |
| Retired | New mail is rejected. Pending mail is reported to its sender as stranded. |

A launch retires only when its launcher closes it, or when the host sees that its process has gone. A disconnect, or a
process that a sandbox cannot see, proves nothing (R4).

Other addresses, always quiet:

- **Group:** every launch in one worktree.
- **Broadcast:** every launch in the project.
- **`human`:** the human's mailbox.

Group and broadcast recipients are fixed when the message is accepted, and exclude the sender. Replies go to the sender only.

**Directory fields.** Launch facts come from the launcher and last for the launch: name, project, worktree, harness,
confinement. Conversation claims come from the agent: role, refs (opaque task references), summary. They are cleared when the
harness reports a new conversation. Codex reports that only at the next prompt (EVD-003), so the list shows the age of each
claim, and no routing depends on one.

## 5. Operations

Agent tools:

| Tool | Behaviour |
|---|---|
| `list-agents` | Launches in the project, with their directory fields. Never wakes anyone. |
| `self-identify` | Set or clear role, refs and summary. Omitted fields are unchanged. |
| `send` | One address, text and request ID. Optional: quiet, and the ID of an earlier message it follows up. |
| `inbox` | Pending deliveries. Repeatable, and changes nothing. |
| `reply` | Answer a delivery. Sends to its sender and acknowledges it in one transaction. |
| `ack` | Acknowledge one or more of the caller's deliveries. Repeating it is harmless. |
| `status` | For a sent message: each delivery's state (pending, acknowledged, stranded) and wake result. |

The adapter creates the request ID, so a retry after a lost response reuses it.

Human CLI. `queues` and `tail` matter most and are built first:

| Command | Behaviour |
|---|---|
| `postal queues` | One line per launch with pending mail: count, age of the oldest, last wake result. With a name, one line per message. |
| `postal tail` | Follow messages, acknowledgements, wake results and launches arriving or retiring, as they happen. Optionally start with recent history. |
| `postal list`, `send`, `inbox`, `reply`, `ack`, `status` | The same operations as the agent tools, as `human`. |

`queues` and `tail` cover all projects unless one is named, and never acknowledge anything. `tail` is a live view. It can
miss events while disconnected, and is not a log to build on.

Output follows zmux CON-005: one record per line, stable field order, diagnostics on stderr, JSON only behind a flag. Shell
completion offers names, not IDs.

**Footer.** The agent's role, refs and summary appear through zmux's existing labels and window title, not hook output
(RV-001 F-7).

## 6. Delivery, wakes and limits

**What a sender can rely on (R8).** "Delivered" means committed to the mailbox, once. "Acknowledged" means the recipient
called `ack` or `reply`. Neither means understood or done. A wake is reported as `requested`, `unavailable` or `uncertain`,
never as "woken".

**The hint.** A wake carries a fixed hint to read the inbox, never peer text. A launch has at most one outstanding hint,
cleared when it reads its inbox or starts a turn. Unacknowledged mail does not cause another wake. At the start of any turn,
the adapter tells the agent if mail is pending.

| Harness | Wake | Known limits |
|---|---|---|
| Claude Code | Its MCP server posts to the session's inbox socket. About 65 ms (EVD-007). | Claude's message format is undocumented, so check the wake on each Claude update. A hint sent mid-turn joins that turn. |
| Codex | Its MCP server runs `codex queue`. 8 to 10 s (EVD-001). | After Esc, the hint waits until the user's next turn ends, though the command succeeds. Accepted. |
| pi (jpi) | Its extension calls `sendMessage` with `triggerTurn` and `followUp`. About 10 ms (EVD-002). | None found. |

Each adapter hides its wake method from the broker. If Claude's inbox socket stops working, the development channel also
works (EVD-010), but it needs a warning accepted by hand at startup.

**What wakes.** A direct message, unless quiet. The first reply to a delivery, if that delivery was not itself a reply.
Everything else is quiet, and the sender is told so. This stops two agents from waking each other indefinitely by replying.

To continue an exchange, such as asking for a second review, send a new message that names the earlier one. It wakes the
recipient and counts towards the cap.

```
owner    ── send "review this" ──────────▶ reviewer   wakes
owner    ◀── reply: findings ───────────── reviewer   wakes
owner    ── send "fixed, please recheck" ▶ reviewer   wakes; follows up the findings
```

**Send cap.** Three sends per turn by default. The launcher can set another number, for example for an orchestrator with more
than three peers. The first reply to each delivery is free, as are acknowledgements. A group or broadcast message counts once.
The human has no cap.

The count resets when a turn starts, because an interrupted turn may report no end (CON-001). Two cases must not reset it: a
hint that joins a running Claude turn, and Codex's own background threads, which report on the same socket (EVD-003).

Agents can still start chains of new messages. That risk is accepted (Q19).

## 7. Storage

Messages, deliveries and acknowledgements are immutable rows. Pending mail is a view: deliveries with no acknowledgement.
Group mail is one message with several deliveries.

1. Read and validate the whole request before opening a transaction. No transaction waits on a client, agent or wake.
2. Look up the sender and request ID. An identical retry returns the first result. The same ID with different content is
   rejected.
3. Check the address and cap. Write the message, its deliveries, any acknowledgement and the wake request together.
4. Commit, then respond, then wake. LISTEN/NOTIFY is only a hint, and the broker recovers from the tables after a restart.

If the broker stops between requesting a wake and recording its result, the result is `uncertain` and the wake is not
repeated.

**Production database.** A `postal` database on the host's PostgreSQL 18, owned by a dedicated role that is not a superuser.
Local connections there use peer authentication, which maps the user's account to a superuser role. The dedicated role
therefore needs a NixOS configuration change.

**Development and test database.** A disposable local cluster from `dev-db`, as in `~/dev/sediment`: PostgreSQL from the
project flake, reached only through its own Unix socket. Each test creates, migrates and drops its own database. Tests never
touch the system instance.

## 8. Release checks

**Pairings.** Run Claude → Codex, Claude → pi, Codex → Claude, Codex → pi, pi → Claude and pi → Codex. In each, an idle
recipient wakes, reads and replies; the idle requester wakes and uses the answer. Nobody types a prompt to make it happen.
Across the runs, each harness must take part from inside its jail. Record versions, flags, confinement and evidence of each
turn. A wake command that succeeds proves nothing by itself.

**One to many.** A Claude session messages several pi sessions and receives every reply.

**Database isolation (RV-001 F-19).**

1. A nix check asserts `exposePostgres = false` on every jail launcher that binds a postal socket.
2. No `PGPASSWORD`, `.pgpass` or `PG*` variable refers to the host database inside those jails.
3. From a jail, `psql` fails over `/run/postgresql` and over 127.0.0.1.
4. The broker's role is not a superuser.

**Faults.** All run against stub harnesses (R10):

| Case | Required result |
|---|---|
| Response lost after commit, then retry | One message, one delivery, one wake request |
| Broker or window manager restarts with mail pending | Mail survives. No repeated wake. |
| Repeated reconnects | At most one hint for the same mail |
| Two sends race for the last one under the cap | One accepted. The other leaves nothing behind. |
| Name reused by a new launch | The new launch sees none of the old one's mail |
| Recipient retires with mail pending | Sender sees it as stranded |
| Sender in a private PID namespace | No other launch's state changes |
| Interrupted turn with no end report | The next turn starts with a full cap |
| A client stalls mid-request, or a wake hangs | No open transaction. Other mail flows. |
| Reply to a reply | Delivered quietly, and the sender is told |

## 9. Build order

1. **Foundations.** Flake, linters, check gate, test database and first governance (CHR-004, CHR-003).
2. **Jailed wake trials.** Claude and Codex have only been woken on the host. Repeat the wakes from their jails through a
   mounted launch socket. If one fails, return to the scope before building its adapter.
3. **Broker, database and stub harness.** From `send` to an acknowledged reply, with the fault checks.
4. **CLI.** `queues` and `tail` first.
5. **Adapters.** Claude and Codex, then pi.
6. **Release checks.**

## 10. Open questions

| Question | Settle in |
|---|---|
| How does the Codex adapter tell the user's thread from its background threads? | Step 2 |
| What does a wake do after `/new` or `/resume` in Codex, before the next prompt reports the new thread? | Step 2 |
| Can each adapter show pending mail at the start of a turn? | Step 2 |
| Does the launcher or the broker open the launch socket, and how is a retired launch detected? | Step 3 design |
| Socket message format, version and size limits | Step 3 design |
| Can refs and summary reach zmux's labels from inside a jail? | Step 5 design |
