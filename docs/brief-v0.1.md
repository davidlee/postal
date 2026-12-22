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
| Launches that the human starts | Launches that an agent starts: they run without messaging |
| Addressing by launch | Guards that bounce mail when the recipient's declarations change (DEC-001) |

## 3. Components and trust

```
 agent ── adapter ── launch socket ──┐
 (one socket per launch)             │
 human ── CLI ────── human socket ───┼── broker ── PostgreSQL
 (host only)                         │
 operator ─ CLI ──── admin socket ───┤
 (host only)                         │
 launcher ─ registration file ───────┘
 (host only)
```

| Component | Language | Responsibility |
|---|---|---|
| Broker, a user service on the host | Common Lisp (SBCL) | Identity, directory, routing, send cap, transactions, wake requests |
| Adapters: an MCP server for Claude and Codex, an extension for pi | TypeScript | Agent tools, wake, turn and conversation reports |
| CLI | TypeScript, sharing the adapters' client code | Human access |
| PostgreSQL | SQL | Messages, deliveries, acknowledgements |

**Identity (DEC-001).** Each launch has its own socket, and the broker takes the sender from the socket. No client supplies a
sender. The launcher sets `POSTAL_SOCKET` to the socket's path, jailed or not. The variable only locates the socket; it is
never taken as proof of who is sending. What the socket proves depends on the caller:

- **Jailed:** only its own launch's socket directory is mounted in the jail, so it can speak only as that launch. Any process
  in the jail can do so.
- **Unjailed:** every host process runs as the same user and can open any socket, including the human and admin ones. This
  prevents mix-ups, not deliberate impersonation.

The human and admin sockets are never bound into a jail. A message from `human` is never an approval. The CLI refuses to run
when `POSTAL_SOCKET` is set, so that an agent does not send as `human` by accident. The human therefore runs it outside agent
sessions.

**Registration and admin socket (DEC-006).** The launcher registers a launch by writing a file, can repeat that safely, and never retires
it. The broker finds the file within about a second, or when it starts later, and retires the launch when its process has ended. An agent
always starts, even if postal is unavailable, but without a registration it has no messaging. The admin socket is only for `postal cap`.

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
| Launch | Registration file and host | Its process has gone. Nothing else ends it. |
| Attachment: an adapter's connection | Broker | It disconnects |
| Conversation | Harness | The user switches conversation, or another harness run starts in the launch |
| Turn | Harness | It ends, is interrupted, or another starts |

A *run* is one start of a harness in a launch. A launch has one current conversation: the one that the main session of its latest run
reported last. A new run starts without one (DEC-005). A launch can have several attachments, and is connected while it has at least
one. In Codex they overlap: an old adapter stays for about 60 s after a switch, and a sub-agent or a `/review` that calls a postal tool
gets its own (EVD-027, EVD-028). Being the newest therefore does not make an adapter the right one (DEC-004):

- **Wakes** name the current conversation, and any live adapter of the latest run can deliver them. The broker alone chooses which. Of
  those, it prefers the one whose process started last, so a reconnect does not change the order.
- **Claims** are judged by the conversation ID on the request, not by the adapter that carried it. A claim from any other conversation is
  ignored. Where a harness supplies no ID, as in Claude, the request says `current` instead. A request that does neither is an error
  (DEC-008).

Hooks use short connections that do not affect presence.

Only the launch's main session may report turns and conversations. For Claude and Codex, a hook event belongs to the main session if it
is `SessionStart` or `UserPromptSubmit`, has no `agent_id`, and has a `transcript_path` that contains its `session_id`. Without the last
condition, a Codex `/review` takes the notice meant for the main conversation (EVD-027).

A nested session, such as a `codex exec` that the agent starts, must stay off the launch's socket. `POSTAL_SOCKET` is therefore blank
in the shell that the agent's commands run in, which covers wrappers and bare binaries, jailed or not (DEC-003). Adapters treat a blank
value as no socket. The CLI treats it as set, and still refuses to run. [The capability table](harness-capabilities.md) says how each
harness does it.

**Starting the adapter.** An adapter starts successfully even if the broker is down or it has no socket, and keeps trying to connect in
the background. In Codex the postal server is marked `required = true`. Otherwise Codex delays it after a conversation switch, and the
launch cannot be woken. The cost is that a broken adapter stops Codex from starting (EVD-024).

| Launch state | Behaviour |
|---|---|
| Connected | Listed. Mail is queued, and wakes the agent unless quiet. |
| Disconnected | Hidden from the default list. Mail is queued. On reconnect the agent gets one hint for mail whose wake is still waiting. A Codex session before its first prompt gets no hint, and sees the mail at that prompt (DEC-010). |
| Retired | New mail is rejected. Pending mail becomes stranded, and its sender is told (§6). |

A disconnect, or a process that a sandbox cannot see, never retires a launch (R4).

Other addresses, always quiet:

- **Group:** every launch in one worktree.
- **Broadcast:** every launch in the project.
- **`human`:** the human's mailbox.

Group and broadcast recipients are fixed when the message is accepted, and exclude the sender. Replies go to the sender only.

**Directory fields.** Launch facts come from the launcher. The name lasts for the launch. Project, worktree, harness and confinement
come from the latest registration, because a session that holds a shell can run several harnesses in turn (DEC-005). Conversation
claims come from the agent: role, refs (opaque task references), summary. They are cleared when the harness reports a new conversation,
and when a new run starts. Codex reports a new conversation only at the next prompt (EVD-028), so the list shows the age of each claim,
and no routing depends on one.

## 5. Operations

Agent tools:

| Tool | Behaviour |
|---|---|
| `list-agents` | Launches in the project, with their directory fields. Never wakes anyone. |
| `self-identify` | Set or clear role, refs and summary. Omitted fields are unchanged. |
| `send` | One address and text. Optional: quiet, and the ID of an earlier message it follows up. |
| `inbox` | Pending deliveries, including notices from postal (§6). Repeatable, and acknowledges nothing. |
| `reply` | Answer a delivery. Sends to its sender and acknowledges it in one transaction. If the sender has retired, it does neither, and tells the agent to use `ack`. |
| `ack` | Acknowledge one or more of the caller's deliveries. Repeating it is harmless. |
| `status` | For a sent message: each delivery's state and wake status (§6). |
| `rally-open` | Start a rally with one other agent (see "Rallies" below). Optional: a limit of round trips (20 at most), and a referee, its reference and the two role labels, all together or none. |
| `rally-close` | End a rally that the caller is in, by its ID. Optional text goes to the other agent as a final quiet message. |
| `rally-show` | The caller's rally, or one given: state, round, holder, role labels, referee and reference, fault. |

**Rallies.** A rally is a turn-taking exchange between two agents that the broker drives: it keeps whose turn it is, and wakes the
new holder when the turn passes, even if that agent has no mail. Without a referee, the holder's first message to the other agent
passes the turn. With a referee, a program that the human has registered by name (`docs/install.md`, "Referees") says whose turn it is.
While an agent holds the turn, its end-of-turn hook refuses a stop, up to three times. A rally ends when its referee says it is over,
when a party closes it, when the human stops it, at its round limit (20 by default), or when a party's session ends.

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
| `postal rally show`, `rally stop` | Show rallies, or end one. |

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

**Stranded notice.** When a launch retires, postal sends one notice for each message it leaves stranded, to that message's
sender. The notice wakes the sender if the message was sent directly, quiet or not. A notice about a stranded reply is quiet, because the
agent that asked has gone (DEC-034). A notice is acknowledged like other mail, but cannot be replied to, and produces no further notice. Several notices share one hint, like any other mail.

**Wake status** is separate, and never claims that a turn started:

| Status | Meaning |
|---|---|
| `quiet` | No wake is due |
| `waiting` | A wake is due, but the recipient is disconnected or has only adapters that cannot wake it, another hint is outstanding, a retry is due, or a Codex session has had no prompt yet |
| `attempting` | An attempt has started and has no result yet |
| `requested` | The harness accepted the hint |
| `failed` | Three attempts had no effect |
| `uncertain` | An attempt started, and its adapter could not tell, its connection was lost, the launch retired, or no result came in 30 s |
| `unneeded` | The recipient saw the mail, or retired, before a hint was sent; or it saw the mail during an attempt that had no effect |

Only `waiting` wakes are dispatched. The broker records `attempting` before it contacts the adapter. An attempt known to have
had no effect returns the wake to `waiting`, up to three attempts in all, with a pause of 10 s before the next. An `uncertain` wake is never repeated, because it may
have worked. When the connection of an attempt is lost, it becomes `uncertain`. After a broker restart, `waiting` wakes are dispatched and `attempting` ones become `uncertain`. Mail whose wake is
`failed` or `uncertain` is shown at the recipient's next turn.

**The hint.** A wake carries a fixed hint to read the inbox, never peer text. In Claude it also names the wake, because Claude drops a message that is the same as the one before it. The hint also says that the mail is from other agents, not from the
user, that the agent may answer ordinary questions, and that it gives no permission that the user has not given (DEC-032). One hint covers all the mail waiting when it is
sent. At the start of every turn, the adapter also tells the agent if mail is pending, even if an earlier notice named the same mail.
A notice can be lost without the broker knowing (EVD-018, EVD-025).

A launch has one hint at a time. While one is `attempting`, or `requested` and outstanding, later mail is `waiting`. A requested
hint stops being outstanding when the agent reads its inbox or is told at a turn start, or after 10 minutes. The time limit is
there because a harness can accept a hint and start no turn. It lets later mail cause a wake, and does not repeat the old hint.

A read or a turn-start notice counts only for the mail it covered. A `waiting` wake for that mail becomes `unneeded`. Anything
that arrives later still gets its wake. Mail that was seen but not acknowledged does not cause another.

- **Order does not matter.** Coverage stands whenever the result of a wake attempt arrives. If the agent has already read the
  mail, a late `requested` leaves no outstanding hint, and a late failure causes no retry.
- **A turn-start report alone covers nothing.** A notice counts once the adapter reports it for the named deliveries. In Claude and
  Codex, the hook reports after it has written the notice well inside its time limit, and then exits at once. In pi, the extension
  reports once the notice is in a model request (DEC-002). Whether the model acted on it is not claimed.

Three attempts, the pause of 10 s and the 10 minutes are starting values to tune.

| Harness | Wake | Known limits |
|---|---|---|
| Claude Code | Its MCP server posts to the session's inbox socket. About 65 ms (EVD-007). | Claude's message format is undocumented, so check the wake on each Claude update. A hint sent mid-turn joins that turn. |
| Codex | Its MCP server runs `codex queue`. 1 to 10 s (EVD-023). | Before the first prompt, postal knows no conversation to wake. The wake stays `waiting` and uses no attempts (DEC-010).<br>After Esc, the hint waits until the user's next turn ends, though the command succeeds. Accepted.<br>After `/new`, `/fork` or `/resume`, the conversation on screen cannot be woken until the next prompt. An earlier hint goes to the old conversation: it runs an unseen turn there, which can read and acknowledge mail, or after about 60 s idle does nothing. Mail still pending is mentioned at that prompt. Accepted (EVD-028). |
| pi (jpi) | Its extension calls `sendMessage` with `triggerTurn` and `followUp`. About 10 ms (EVD-002). | None found. |

Each adapter hides its wake method from the broker. If Claude's inbox socket stops working, the development channel also
works (EVD-010), but it needs a warning accepted by hand at startup.

**What wakes.** Only these:

- A direct message, unless quiet.
- The first reply to a direct message, quiet or not. Quiet means "do not interrupt you", not "do not wake me".
- A stranded notice for a direct message, but not for a reply.

Everything else is quiet, including replies to replies and to group or broadcast messages, and the sender is told so. This stops
two agents from waking each other indefinitely by replying.

**In a rally** the turn decides, not the message type. Mail between the two parties of an open rally never wakes by itself, and a
message that passes the turn wakes nobody directly. The broker sends the new holder a turn notice, a message from postal with no
sender, and that notice wakes it. A nudge, which repeats the notice to a holder that has dropped the ball, wakes it too. Rally
notices about how a rally ended are quiet. Before a rally is open, while it is still binding its roles, mail keeps the rules above.

To continue an exchange, such as asking for a second review, send a new message that names the earlier one. It wakes the
recipient and counts towards the cap.

```
owner    ── send "review this" ──────────▶ reviewer   wakes
owner    ◀── reply: findings ───────────── reviewer   wakes
owner    ── send "fixed, please recheck" ▶ reviewer   wakes; follows up the findings
```

**Send cap.** Three sends per turn by default, as a starting value to tune. It can be set per session, for example for an orchestrator with
more than three peers: for now only at launch (`POSTAL_SEND_CAP`, 1 to 1000), and later also while running (`postal cap`, which comes with the CLI). Agents have no tool to change it. The
first reply to each delivery is free, as are acknowledgements. In a rally without a referee, the message that passes the turn is
not counted and not refused. A group or broadcast message counts once. The human has no cap.

No cap applies while the current turn is unknown: before the first report of a turn, and after a new harness has started in the session.

The count resets when the main session reports the start of a turn whose ID is not the current one. pi has no turn ID, so its extension
makes one at each turn start (EVD-014). It does not wait for an end
report, because an interrupted turn may send none (CON-001). These do not reset it: a repeated report of the current turn, a
hint that joins a running Claude turn, a reconnect, or a broker restart. Reports from Codex's own background threads, which use
the same socket, must not reset it either; the main-session rule (§4) rejects them.

A late report of an earlier turn can reset the count and allow a few extra sends. That is accepted. Rejecting every turn ID seen
before could leave a rewound or forked session unable to send. The cap limits cost; it is not a security control, because the
broker trusts the adapter's turn reports.

Agents can still start chains of new messages. That risk is accepted (Q19).

## 7. Storage

Messages, deliveries and acknowledgements are immutable rows. Pending mail is a view: deliveries with no acknowledgement, to a
launch that has not retired. Group mail is one message with several deliveries. The broker is the only writer, through one
transaction for each accepted request. Retiring a launch and writing its stranded notices is also one transaction.

These must also survive a broker restart: launch registrations and retirements, each launch's directory fields and cap,
request IDs with their results, the current conversation, the current turn and its sends, and wakes with their attempts. Without the
conversation, Codex cannot be woken until the next prompt (EVD-023). Connections do not survive. Adapters reconnect, and send their
start time again.

1. Read and validate the whole request before opening a transaction. No transaction waits on a client, agent or wake.
2. Look up the sender and request ID, before any other check. An identical retry returns the first result. The same
   ID with different content is rejected.
3. Check the address and cap. Write the message, its deliveries, any acknowledgement and the wake request together.
4. Commit. Then respond to the sender and dispatch the wake independently: neither waits for the other. The tables hold the
   wakes still due.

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

For unjailed launches, each adapter uses its own launch's socket, and the CLI refuses to run inside an agent session. Jailed or
not, a nested harness started from the agent's shell does not connect, through its wrapper or not, and the main session stays connected.

**Faults.** All run against stub harnesses (R10):

| Case | Required result |
|---|---|
| Response lost after commit, then retry | One message, one delivery, one wake request |
| Response lost, then the recipient retires, then retry | The original result |
| Broker or window manager restarts with mail pending | Mail survives |
| Broker stops after commit, before the wake attempt | The wake is dispatched after restart |
| Broker stops after the attempt starts, before its result | `uncertain`. Not repeated. |
| Broker restarts, or the adapter reconnects, mid-turn | Sends already made still count |
| The current turn is reported again | Sends already made still count |
| A background thread reports a turn or a conversation | The cap, the hint and the conversation claims are unchanged |
| A session rewinds or forks, then starts a new turn | It starts with a full cap |
| Mail arrives while a wake attempt is in progress | No second attempt starts until the first has a result |
| Mail is read, then its wake is reported `requested` | No outstanding hint for that mail. Later mail gets its wake at once. |
| Mail is read, then its wake is reported as having no effect | No retry |
| The adapter fails between the turn start and its notice | The mail still gets its wake |
| Mail is read while its wake is `waiting` | No wake. The status is `unneeded`. |
| A wake attempt has no effect | Retried, then `failed` after three attempts |
| A hint is accepted but no turn starts | After the time limit, later mail still gets a wake |
| Mail arrives while the recipient reads its inbox | It is in that read, or it still gets its wake |
| Sender stops reading its socket after commit | The recipient is still woken |
| New attachment connects, then the old one disconnects | The launch stays connected |
| An old conversation's adapter reconnects after a newer one, also across a broker restart | Wakes still reach the current conversation |
| An adapter of a sub-agent or an old conversation sends a claim | The launch's claims are unchanged. Exception: a Claude sub-agent's claim looks like the main session's, and is accepted (DEC-008). |
| An adapter starts with the broker down, or with no socket | It answers its harness, which starts normally |
| Broker starts after a jailed harness is already running | It gets messaging, with no harness restart and no new mount |
| Repeated reconnects | At most one hint for the same mail |
| Two sends race for the last one under the cap | One accepted. The other leaves nothing behind. |
| Two replies to one delivery race | One is free and may wake. The other is quiet and counts towards the cap. |
| Name reused between discovery and send | Rejected. The new launch gets nothing. |
| Name reused with mail pending | The new launch sees none of the old one's mail |
| Group membership changes after a send | The original recipients are unchanged |
| Body contains newlines or terminal escapes | One safe line in `queues` and `tail` |
| Recipient retires with mail pending | The sender gets one notice and wakes, and `status` shows the mail as stranded |
| Sender of a stranded message has also retired | No further notice |
| Reply to a sender that has retired | Nothing is sent. The delivery stays pending. |
| Sender in a private PID namespace | No other launch's state changes |
| Interrupted turn with no end report | The next turn starts with a full cap |
| A client stalls mid-request, or a wake hangs | No open transaction. Other mail flows. |
| Reply to a reply, or to a group or broadcast message | Delivered quietly, and the sender is told |
| First reply to a quiet direct message | It wakes the sender |

## 9. Build order

1. **Foundations.** Flake, linters, check gate, test database and first governance (CHR-004, CHR-003).
2. **Jail trials (SL-002).** Claude and Codex have only been woken on the host. Repeat the wakes, and the turn and conversation
   reports, from their jails through a mounted launch socket. Check socket isolation at the same time. The result is a table of
   capabilities for each harness. Every cell is verified, unsupported with an accepted mitigation, or release-blocking. If one
   blocks the release, return to the scope before building on it. Steps 1 and 2 can run in parallel. Trials finished 2026-12-16: nothing
   blocks the release, and [the table](harness-capabilities.md) has the results.
3. **Launches and attachments.** The socket protocol, registration, retirement and reconnection, with stub harnesses.
   **Between steps 3 and 4: real launchers (IMP-001).** They register each launch and mount its socket in the jail, which step 4 needs.
4. **Mailbox and agent tools.** Send, inbox, reply and ack, then the agent tools in the real harnesses, without wakes. This is the first usable version: the human prompts an agent to check its mail. Daily use needs the
   production database role (CHR-005).
5. **Wakes and send cap.** They come before the CLI (DEC-017, DEC-019), and steps 5 and 6 are one slice (SL-006). Dispatch, recovery and turn accounting, with stub harnesses. They belong together because both depend
   on turn starts.
6. **Wakes in the real adapters.** Claude and Codex, then pi, then the six pairings.
   **Between steps 6 and 7: the CLI.** `queues` and `tail`, then `postal cap`.
7. **Group and broadcast addressing, and the footer.** Nothing earlier depends on them.

Each step brings its own fault checks. The remaining release checks run at the end.

## 10. Open questions

| Question | Settle in |
|---|---|
| Can refs and summary reach zmux's labels from inside a jail? The existing relay carries only `state`. | Step 7 design |

**Answered by the design of step 3.** Details are in [that design](../.doctrine/slice/003/design.md), sections 2 and 3.

| Question | Answer |
|---|---|
| Who registers a launch later, when the broker is back? In the existing relay the launcher has by then become the jail process. | Nobody has to. The launcher leaves a file before it becomes the jail process, and the broker reads it when it starts (DEC-006). |
| Does the launcher's relay or the broker open the launch socket, and how is a retired launch detected? | The broker opens it, in a directory that the launcher made and the jail has mounted. Once a second it looks in `/proc` for the session's process. If that has gone, the launch retires. If the broker cannot tell, nothing changes (DEC-006). |
| Socket protocol: format, version, size limits, matching replies to requests, and the wake timeout (Codex takes up to 10 s) | One JSON object on each line, in UTF-8, both ways (DEC-007). `hello` carries version 1. A line has at most 1 MiB. An answer repeats the ID of its request. A wake without a result after 30 s counts as `uncertain`. |

**Answered by the jail trials (step 2).** Details are in [the capability table](harness-capabilities.md).

| Question | Answer |
|---|---|
| How does the Codex adapter tell the user's thread from its background threads? | By the main-session rule in §4 (EVD-027). Automatic approval review was not tried. |
| What does a wake do after `/new` or `/resume` in Codex, before the next prompt? | It goes to the old conversation (§6, EVD-028). |
| Can each adapter show pending mail at the start of a turn? | Yes (EVD-013, EVD-018, EVD-025). |
| Do Codex's background threads start MCP servers of their own? | A sub-agent and a `/review` do, when they call a postal tool. The memories thread did not (EVD-027). |
| Does each harness report a new turn ID after a rewind or fork? | Claude and Codex do (EVD-019, EVD-026). pi has no turn ID, so its extension makes one (EVD-014). |
| Does switching back to a conversation in Codex within 60 s reuse its old MCP server? | No. It starts a new one (EVD-029). |
