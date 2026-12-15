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

**Identity (DEC-001).** Each launch has its own socket, and the broker takes the sender from the socket. No client supplies a
sender, and nothing comes from the environment. What that proves depends on the caller:

- **Jailed:** only its own launch's socket is bound into the jail, so it can speak only as that launch. Any process in the
  jail can do so.
- **Unjailed:** every host process runs as the same user and can open any socket, including the human and admin ones. This
  prevents mix-ups, not deliberate impersonation.

The human and admin sockets are never bound into a jail. A message from `human` is never an approval.

**Launcher and admin socket.** The launcher registers a launch, can repeat that safely, and retires it. An agent always starts,
even if postal is unavailable, but without a registration it has no messaging. It can be registered later, when the broker is
back.

**Boundary (R6).** A jailed agent can send and receive messages. Postal gives it no other access to the host: no session
control, terminal input, configuration writes, transcripts or SQL. Peer text is untrusted, and the inbox shows whether the
sender was jailed. Keep secrets out of messages.

**Agents use tools, not the CLI.** Codex's sandboxed shell reaches the socket only when its network access is on. Its MCP
server always can (EVD-006).

**Accepted risks.** A jailed agent can wake an unjailed one, and its text then enters a session with host tools (RSK-001).
The second use above relies on this. Unrelated repositories with the same directory name share a project (RSK-002).

## 4. Addressing

Discovery returns each launch's name and its launch ID, `NAME@PID-CREATED`. Agents send to the launch ID, copied as given. If
that launch has gone and another has taken its name, the send is rejected. The human CLI also accepts a bare name, meaning the
launch that has it now. Mail never moves to another launch, and a reused name inherits nothing.

Four lifecycles are separate, and an event in one implies nothing about the others:

| Lifecycle | Reported by | Ends when |
|---|---|---|
| Launch | Launcher and host | The launcher closes it, or its process has gone |
| Attachment: the adapter connection that receives wakes | Broker | It disconnects, or a newer one replaces it |
| Conversation | Harness | The user switches conversation |
| Turn | Harness | It ends, is interrupted, or another starts |

A launch has one current attachment, and the newest wins. A late disconnect from an old one changes nothing. This happens in
practice: Codex keeps its old MCP server connected for 60 s after a switch (EVD-003). Hooks use short connections that do not
affect presence.

| Launch state | Behaviour |
|---|---|
| Connected | Listed. Mail is queued, and wakes the agent unless quiet. |
| Disconnected | Hidden from the default list. Mail is queued. On reconnect the agent gets one hint for mail whose wake is still waiting. |
| Retired | New mail is rejected. Pending mail is reported to its sender as stranded. |

A disconnect, or a process that a sandbox cannot see, never retires a launch (R4).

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
| `send` | One address and text. Optional: quiet, and the ID of an earlier message it follows up. |
| `inbox` | Pending deliveries. Repeatable, and changes nothing. |
| `reply` | Answer a delivery. Sends to its sender and acknowledges it in one transaction. |
| `ack` | Acknowledge one or more of the caller's deliveries. Repeating it is harmless. |
| `status` | For a sent message: each delivery's state and wake status (§6). |

**Retries.** The adapter gives each `send`, `reply` and `ack` call a request ID, and reuses it when it retries after a lost
connection or broker restart. A repeat with the same launch and request ID returns the first result, even if the recipient has
since retired or the cap is spent. If the adapter itself restarts, or the agent calls the tool again, that is a new request
and can send a second message.

Human CLI. `queues` and `tail` matter most and are built first:

| Command | Behaviour |
|---|---|
| `postal queues` | One line per launch with pending mail: count, age of the oldest, last wake status. With a name, one line per message. Stranded mail is listed separately. |
| `postal tail` | Follow messages, acknowledgements, wake results and launches arriving or retiring, as they happen. Shows a short preview of each body; a flag shows it in full. Optionally start with recent history. |
| `postal cap` | Show or change a running session's send cap. Uses the admin socket. |
| `postal list`, `send`, `inbox`, `reply`, `ack`, `status` | The same operations as the agent tools, as `human`. |

`queues` and `tail` cover all projects unless one is named, and never acknowledge anything. `tail` is a live view. It can
miss events while disconnected, and is not a log to build on.

Output follows zmux CON-005: one record per line, stable field order, diagnostics on stderr, JSON only behind a flag. Shell
completion offers names, not IDs.

Text from agents is untrusted wherever it is displayed: the CLI, labels and window titles. Escape control characters and
newlines, and limit the length. The stored message is unchanged.

**Footer.** The agent's role, refs and summary appear through zmux's existing labels and window title, not hook output
(RV-001 F-7).

## 6. Delivery, wakes and limits

**What a sender can rely on (R8).** "Delivered" means committed to the mailbox, once. "Acknowledged" means the recipient
called `ack` or `reply`. Neither means understood or done. A delivery is `pending`, `acknowledged` or `stranded` (the launch
retired first).

**Wake status** is separate, and never claims that a turn started:

| Status | Meaning |
|---|---|
| `quiet` | No wake is due |
| `waiting` | A wake is due and has not been attempted, for example because the recipient is disconnected |
| `requested` | The harness accepted the hint |
| `failed` | The attempt had no effect |
| `uncertain` | The attempt started and its result is unknown |

The broker records that an attempt has started before it contacts the adapter. After a restart it dispatches `waiting` wakes.
An attempt with no recorded result becomes `uncertain`. Only `waiting` wakes are dispatched, so `failed` and `uncertain` ones
are never repeated; that mail is shown at the recipient's next turn.

**The hint.** A wake carries a fixed hint to read the inbox, never peer text. One hint covers all the mail waiting when it is
sent. A launch has at most one outstanding, meaning `requested` and not yet settled, so a `failed` or `uncertain` attempt does
not block the next wake. At the start of any turn, the adapter tells the agent if mail is pending.
Reading the inbox, or being told at a turn start, settles the hint only for the mail it covered. Anything that arrives later
still gets its wake. Unacknowledged mail does not cause another.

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

**Send cap.** Three sends per turn by default, as a starting value to tune. It can be set per session, at launch or while
running (`postal cap`), for example for an orchestrator with more than three peers. Agents have no tool to change it. The
first reply to each delivery is free, as are acknowledgements. A group or broadcast message counts once. The human has no cap.

The count resets when a turn starts, because an interrupted turn may report no end (CON-001). Two cases must not reset it: a
hint that joins a running Claude turn, and Codex's own background threads, which report on the same socket (EVD-003). Nor does
a repeated or late report of an earlier turn, a reconnect, or a broker restart. The cap limits cost; it is not a security
control, because the broker trusts the adapter's turn reports.

Agents can still start chains of new messages. That risk is accepted (Q19).

## 7. Storage

Messages, deliveries and acknowledgements are immutable rows. Pending mail is a view: deliveries with no acknowledgement, to a
launch that has not retired. Group mail is one message with several deliveries. The broker is the only writer, through one
transaction for each accepted request.

These must also survive a broker restart: launch registrations and retirements, each launch's directory fields and cap,
request IDs with their results, the current turn and its sends, and wakes with their attempts. Attachments do not survive;
adapters reconnect.

1. Read and validate the whole request before opening a transaction. No transaction waits on a client, agent or wake.
2. Look up the sender and request ID, before any other check. An identical retry returns the first result. The same
   ID with different content is rejected.
3. Check the address and cap. Write the message, its deliveries, any acknowledgement and the wake request together.
4. Commit. Then respond to the sender and dispatch the wake independently: neither waits for the other. The tables hold the
   wakes still due. LISTEN/NOTIFY is only a hint that there is work.

**Production database.** A `postal` database on the host's PostgreSQL 18, owned by a dedicated role that is not a superuser.
Local connections there use peer authentication, which maps the user's account to a superuser role. The dedicated role
therefore needs a NixOS configuration change (CHR-005).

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

**Socket isolation.** With two launches of the same project, each in its own jail:

1. Neither can reach the other's socket, the human socket or the admin socket.
2. After a launch retires, its socket cannot act for a launch that reuses its name.
3. After a broker restart, each socket still maps to its own launch.

**Faults.** All run against stub harnesses (R10):

| Case | Required result |
|---|---|
| Response lost after commit, then retry | One message, one delivery, one wake request |
| Response lost, then the recipient retires, then retry | The original result |
| Broker or window manager restarts with mail pending | Mail survives |
| Broker stops after commit, before the wake attempt | The wake is dispatched after restart |
| Broker stops after the attempt starts, before its result | `uncertain`. Not repeated. |
| Broker restarts mid-turn | Sends already made still count |
| Mail arrives while the recipient reads its inbox | It is in that read, or it still gets its wake |
| Sender stops reading its socket after commit | The recipient is still woken |
| New attachment connects, then the old one disconnects | The launch stays connected |
| Repeated reconnects | At most one hint for the same mail |
| Two sends race for the last one under the cap | One accepted. The other leaves nothing behind. |
| Two replies to one delivery race | One is free and may wake. The other is quiet and counts towards the cap. |
| Name reused between discovery and send | Rejected. The new launch gets nothing. |
| Name reused with mail pending | The new launch sees none of the old one's mail |
| Group membership changes after a send | The original recipients are unchanged |
| Body contains newlines or terminal escapes | One safe line in `queues` and `tail` |
| Recipient retires with mail pending | Sender sees it as stranded |
| Sender in a private PID namespace | No other launch's state changes |
| Interrupted turn with no end report | The next turn starts with a full cap |
| A client stalls mid-request, or a wake hangs | No open transaction. Other mail flows. |
| Reply to a reply | Delivered quietly, and the sender is told |

## 9. Build order

1. **Foundations.** Flake, linters, check gate, test database and first governance (CHR-004, CHR-003).
2. **Jail trials.** Claude and Codex have only been woken on the host. Repeat the wakes, and the turn and conversation
   reports, from their jails through a mounted launch socket. Check socket isolation at the same time. If any of these fails,
   return to the scope before building on it.
3. **Launches and attachments.** Registration, retirement and reconnection, with stub harnesses.
4. **Mailbox and CLI.** Send, inbox, reply and ack, then `queues` and `tail`.
5. **Wakes.** Dispatch and recovery, with stub harnesses.
6. **Turn accounting.** The send cap.
7. **Adapters.** Claude and Codex, then pi, then the six pairings.
8. **Group and broadcast addressing.** Nothing earlier depends on it.

Each step brings its own fault checks. The remaining release checks run at the end.

## 10. Open questions

| Question | Settle in |
|---|---|
| How does the Codex adapter tell the user's thread from its background threads? | Step 2 |
| What does a wake do after `/new` or `/resume` in Codex, before the next prompt reports the new thread? | Step 2 |
| Can each adapter show pending mail at the start of a turn? | Step 2 |
| Do Codex's background threads start MCP servers of their own? One could become the current attachment. | Step 2 |
| Does the launcher's relay or the broker open the launch socket, and how is a retired launch detected? | Step 3 design |
| Socket protocol: format, version, size limits, matching replies to requests, and the wake timeout (Codex takes up to 10 s) | Step 3 design |
| Can refs and summary reach zmux's labels from inside a jail? The existing relay carries only `state`. | Step 7 design |
