<!-- doctrine:section sec-1 -->
## 1. What this slice builds, and where it stops

Today the human sees postal's mail only through the broker's log or SQL, cannot write to an agent, and cannot change a send cap without
a restart. Mail to `human` is refused (DEC-018). After this slice the human has a program, `postal`, on the host:

- `postal queues` and `postal tail` show who has mail waiting and what happens, across all projects. They change nothing.
- `postal list`, `send`, `inbox`, `reply`, `ack`, `status` and `thread` let the human take part as the address `human`.
- An agent can write to `human`. The broker then raises a critical desktop notification.
- `postal cap` shows or changes the send cap of a running launch.

The broker gains two sockets beside the launch sockets: the **human socket** and the **admin socket**. Neither is ever inside a
launch's directory, so no jail can reach them (ADR-001).

```mermaid
flowchart LR
  subgraph host["host, outside every jail"]
    cli["postal (CLI)"]
    hs["human.sock"]
    as["admin.sock"]
  end
  subgraph broker["broker"]
    path["change path<br/>(state lock, one transaction)"]
    pub["tail publisher"]
    notifier["notifier thread"]
  end
  subgraph jail["a launch's directory (a jail mounts it)"]
    ls["postal.sock"]
  end
  adapter["adapter / hook"]
  db[("PostgreSQL")]
  ns["notify-send"]
  cli -- "queues, tail, list, send, inbox,<br/>reply, ack, status, thread" --> hs
  cli -- "cap" --> as
  adapter --> ls
  hs --> path
  as --> path
  ls --> path
  path --> db
  path -- "events, after commit" --> pub
  pub -- "event lines" --> hs
  path -- "notify effect, after commit" --> notifier --> ns
```

The diagram shows ownership. Every request that changes the store, from any socket, goes through the one change path; the new
reads (`queues`, `thread`, `tail`'s history) take the same state lock and one transaction without `decide` (`read-under-lock`, §4);
only the human and admin hellos, which touch no state, are answered by the connection's own thread (§3). Events for `tail` and notifications
both leave the path only after the transaction has committed.

Words that the rest uses:

| Word | Meaning |
|---|---|
| Address | Something that can send and receive mail: a launch, or `human`. One row of the new table `addresses`. |
| Owner | Whom a socket belongs to: a launch ID, `human` or `admin`. The broker takes identity from the socket, never from a request (ADR-001). |
| Name | A launch's zmx session name, the part of its ID before `@`, such as `postal.14`. Unique among live launches. |
| Short ID | The first 8 characters of a message or delivery UUID, as the CLI shows it. The broker accepts a prefix of 6 or more on the human socket. |
| Event | One line that the broker pushes to a `tail` subscriber for one committed fact. |
| Subscriber | A human-socket connection that has sent `tail`. |
| Cap in force | The send cap that a turn is held to: the override, else the run's `send_cap`, else 3. |

**Decisions that this design rests on**, all accepted by the user:

| Decision | Effect here |
|---|---|
| DEC-035 | The table `addresses`, with one row `human`. Mail references addresses instead of launches (§2). It supersedes DEC-018. |
| DEC-036 | The human's `send`, `reply` and `ack` replay like a launch's, keyed by address and request ID (§2, §4). |
| DEC-037 | `human` is a sender like a launch, but is never woken and has no cap. Mail to `human` is quiet (§4). |
| DEC-038 | Two new sockets that speak protocol version 1, with hello roles `human` and `admin` (§3). |
| DEC-039 | The broker resolves bare names and ID prefixes for the human (§3, §4). |
| DEC-040 | `tail` subscribes on the human socket; a reader that falls behind is disconnected (§5). |
| DEC-041 | A broker notifier thread runs `notify-send -u critical` for mail to `human` (§6). |
| DEC-042 | `postal cap` sets an override that lasts for the launch (§7). |
| inq-9, inq-10 | The formats of `thread` and `queues` (§8). |
| inq-11 | Where the tests go (§9). |

Older rules that bind it: ADR-001 (identity from the socket; no socket of the human or admin in a jail; a slow client never delays
mail), ADR-002 (TypeScript CLI on the shared client, no third language), POL-001 (the gate, 30 s), DEC-003 (the CLI refuses to run
when `POSTAL_SOCKET` is set, blank included), DEC-006 (the admin socket serves `cap` only), DEC-007 and DEC-022 (additions keep
version 1), DEC-011 (one state lock, one database connection), DEC-012 (decide in a pure core, commit, then act), DEC-016 (the CLI on
the host through `~/flakes`, never in jails), DEC-023 (bounded bodies and answers), DEC-026 (only a connection's own thread writes to
it), DEC-030 and DEC-031 (the cap's columns and `POSTAL_SEND_CAP`), and brief §5 with zmux CON-005 (output and escaping).

**Trust.** An unjailed agent can still open both new sockets (brief §3). The CLI's refusal inside an agent session prevents mix-ups,
not impersonation. So a message from `human` is never an approval, and nothing in this design treats it as one.

**Left out.** Group and broadcast addresses and the footer (step 7). IMP-004, checking a send whose answer was lost. RSK-001. Agents
using the CLI. A full-screen interface. A dependable event log: `tail` is a live view and can miss events. Front ends for Emacs or zp.

<!-- doctrine:section sec-2 -->
## 2. Storage

One migration, `broker/migrations/0005-human.sql`, opens the human's mailbox (DEC-035), keys the human's request records (DEC-036),
adds the cap override (DEC-042) and the indexes that the new reads need.

**Current.** `messages.sender`, `deliveries.recipient`, `requests.launch`, `claims.launch` and `hints.launch` reference
`launches(id)` (`0002-mailbox.sql`, `0003-wakes.sql`). A launch row carries process facts that the check tests and retires.
`wakes` has no launch column.

**Target.**

```mermaid
erDiagram
  addresses ||--o| launches : "id"
  addresses ||--o{ messages : "sender"
  addresses ||--o{ deliveries : "recipient"
  addresses ||--o{ requests : "address"
  launches ||--o{ claims : "launch"
  launches ||--o{ hints : "launch"
```

`addresses` is the set of everything that can send or receive mail. Process facts, claims and hints stay with launches, because
only a launch has a process, a conversation or a hint. So `human` can never enter the check, a wake or the send counter by way of
a foreign key.

```sql
create table addresses (
  id text primary key                                               -- 'human', or a launch ID
);
insert into addresses (id) select id from launches;                   -- every existing launch, first
insert into addresses (id) values ('human');

alter table launches   add constraint launches_id_fkey foreign key (id) references addresses (id);
alter table messages   drop constraint messages_sender_fkey,
                       add constraint messages_sender_fkey foreign key (sender) references addresses (id);
alter table deliveries drop constraint deliveries_recipient_fkey,
                       add constraint deliveries_recipient_fkey foreign key (recipient) references addresses (id);
alter table requests   drop constraint requests_launch_fkey;
alter table requests   rename column launch to address;
alter table requests   add constraint requests_address_fkey foreign key (address) references addresses (id);

alter table launches add column cap_override integer check (cap_override between 1 and 1000);  -- null: none (DEC-042)

create index messages_by_sender  on messages (sender);          -- thread, status prefixes (DEC-039)
create index messages_by_sent_at on messages (sent_at);         -- tail history, thread order
create index acknowledgements_by_at on acknowledgements (at);   -- tail history
create index hints_by_started_at on hints (started_at);         -- tail history
```

- **Order.** The backfill runs before any new foreign key, so every existing `messages.sender` and `deliveries.recipient` already
  has its address. The migration runs in one transaction (`migrate`, `broker/store.lisp`), so a failure leaves the old schema.
- **No format check on `addresses.id`.** It is a set of keys and nothing more. The store already holds and tolerates a malformed
  launch row: `a-bad-launch-does-not-stop-the-check` (`broker/t/check-test.lisp`) stores `not-a-launch` and checks that the check
  isolates it. A format check would refuse that row, at registration and when a schema-4 database holding one migrates.
  Registration already validates names. A witness migrates a schema-4 database holding such a row, and the existing test stays
  as it is.
- **Notices keep a null sender.** `messages.sender` stays nullable, and its check constraint is unchanged: a stranded notice is
  from postal, not from an address.
- **A launch's address comes first.** `store-fact :launch-registered` inserts the `addresses` row, then the `launches` row, in the
  same transaction. A new run inserts nothing.
- **`requests.address`.** The column is renamed, because it now holds `human` too (DEC-036 left the name to design). Two queries
  change: `read-request-record` and `store-fact :request-recorded`.
- **Mail to `human` gets no `wakes` row**, because it is quiet (DEC-037). `hints` and `claims` never name `human`.
- **The cap in force** is `coalesce(cap_override, send_cap, 3)`. `:run-started` keeps writing `send_cap` from the new run's
  registration and leaves `cap_override` alone (§7).
- **Going back.** An older broker refuses a database with migration 5 (`newer-database`). Rollback is the restore of CHR-009's
  backup, as for every migration so far; `docs/install.md` says so.

The four indexes serve reads under the state lock, which must stay short (DEC-011). `strandings` and `launches` stay small in v0.1
and get none. `deliveries_by_recipient` already serves the human's inbox, `queues` and delivery prefixes.

<!-- doctrine:section sec-3 -->
## 3. The sockets and the protocol

### Where the sockets are

The runtime directory is the broker's (`POSTAL_RUNTIME_DIR`, else `$XDG_RUNTIME_DIR/postal`). The CLI finds it by the same rule
as the launcher (`launcher/postal-launch.ts`, `runtimeDirectory`).

```
<runtime>/
  human.sock            new, mode 0600, owner human
  admin.sock            new, mode 0600, owner admin
  launches/<id>/postal.sock   a jail mounts only this directory (~/flakes/agents/postal-launch.nix: --ro-bind-try "$postal_dir")
  registrations/ …
```

Both new sockets sit beside `launches/`, never inside it, so no jail mount can include them (DEC-038, ADR-001). They are opened
with the same `listen-in` as a launch socket (mode 0600, no link followed), and by the same rule: **every check opens each of them
that is not open**, as it does the socket of a live launch. `open-launch-socket` already leaves an open one as it is. So:

- a broker whose first attempt fails (a stale file that cannot be removed, say) keeps trying once a second, and logs the problem
  once while it lasts (`check-launches`' problem keys);
- when an accept loop fails, `accept-connections` forgets the listener as it does for a launch (`shut-down`), and the next check
  opens it again. No endpoint stays down while the broker looks healthy.

`stop-broker` closes them with the launch sockets, after the last check. Their files are left, as a launch socket's is, and the
next start replaces them.

### Owners

Today a listener, its connections, the handler and `post` are keyed by launch ID (`broker/socket-server.lisp`). They become keyed
by an **owner**: a launch ID, `:human` or `:admin`. The table `launch-sockets` becomes `listeners`, keyed by the owner's text
(`human`, `admin`, or the launch ID text). `post`, `open-launch-socket` and the handler take an owner. `open-launches` still lists launch listeners only, as its
callers and tests expect; the human and admin listeners are not launches. Nothing else in the socket server changes, except the
subscriber bound of §5.

### Hello

```json
{"type":"hello","id":"…","version":1,"role":"human"}
{"type":"hello","id":"…","version":1,"role":"admin"}
```

These hellos carry no run, instance or start time. The role must match the socket's owner: `adapter` or `hook` on a launch
socket, `human` on the human socket, `admin` on the admin socket. Any other role is refused with `bad-message`, as a bad hello
is today; the connection is still not greeted, so its next request is refused with `hello-required`, which closes it. The result is `{"owner":"human"}` or `{"owner":"admin"}`; a launch
socket's stays `{"launch":"…"}`.

A launch's hello goes through `decide` as today: it may start a run and attaches the connection to the launch's memory. The human
and admin hellos have no row, no run and no memory to change, so they do not take the change path. `serve-line` answers them in
the connection's own thread: it records the role on the connection and writes the result. A second hello on a greeted connection
is refused with `bad-message`, as today.

### Which requests each socket takes

`read-request` today takes `greeted-p`. It takes the socket's **owner** and the connection's **role** instead (role NIL before a
hello): `(read-request line owner role)`. The hello rules check the hello's role against the owner (the table above), and
`*request-table*`'s rows gain the roles that may send each type. The hello's `role` slot and `role-named` gain `:human` and
`:admin`. A known type sent on the wrong socket is refused with a new code, `wrong-socket`, which keeps the connection open.

| Request | Launch socket | Human socket | Admin socket |
|---|---|---|---|
| `report-*`, `result`, `error`, `self-identify` | yes | — | — |
| `list-agents`, `send`, `inbox`, `reply`, `ack`, `status` | yes | yes, human field forms | — |
| `queues`, `thread`, `tail` (new) | — | yes | — |
| `cap` (new) | — | — | yes |

So `cap` is refused on every launch socket and on the human socket, and launch requests are refused on the admin socket (DEC-006,
DEC-038).

### Human field forms (DEC-039)

On the human socket, and only there, five fields accept more. The agents' forms are unchanged.

| Field | Launch socket | Human socket |
|---|---|---|
| `send.to` | launch ID, or `human` | launch ID, or a name (`name-p` of `core/launch-id.lisp`). Not `human`: the human does not write to itself. |
| `send.follows` | UUID | UUID, or a prefix |
| `reply.delivery` | UUID | UUID, or a prefix |
| `ack.deliveries[]` | UUIDs | UUIDs or prefixes |
| `status.message` | UUID | UUID, or a prefix |

A **prefix** is 6 to 36 characters that begin some lower-case UUID text: hex digits, with hyphens only where a UUID has them. The
CLI lower-cases what the human types. The broker resolves names and prefixes inside the request's transaction (§4).

### New requests, and new fields

```json
{"type":"queues","id":"…","name":"postal.14","project":"postal","stranded":false}
{"type":"thread","id":"…","address":"postal.14","limit":50}
{"type":"tail","id":"…","history":20,"full":false}
{"type":"cap","id":"…","launch":"postal.14","set":10}
```

| Request | Fields | Value of its result |
|---|---|---|
| `list-agents` (human only) | `retired`: optional boolean, adds retired launches, newest first, at most 500 (§4) | as today, each agent with `project` and `retired`, plus `more` (fitted to 960 KiB, §4) |
| `status` | as today | as today, plus `message`: the full message ID it resolved (§8) |
| `queues` | `name`, `project`: optional strings. `stranded`: optional boolean. | `{"queues":[…],"deliveries":[…],"stranded":N,"strandings":[…],"more":bool}` (§8) |
| `thread` | `address`: optional name, launch ID or `human`; absent means `human`. `limit`: 1 to 500, default 50 (DEC-023). `full`: boolean, default false: whole bodies instead of 200 code points. | `{"address":"…","entries":[…],"more":bool}` (§8) |
| `tail` | `history`: 0 to 500, default 0. `full`: boolean, default false. | `{"events":[…],"more":bool}`, then event lines (§5) |
| `cap` | `launch`: a name or launch ID. `set`: 1 to 1000 sets the override, `null` clears it, absent only shows. | `{"launch":"…","cap":N,"source":"override"\|"launch"\|"default","sends":N,"turn":bool}` (§7) |

`queues` and `thread` answer with at most one line of 960 KiB, like `inbox` (`+inbox-line-limit+`): entries that do not fit are
left out and `more` is true. None of the four is recorded for replay. `queues`, `thread` and `tail` change nothing, so a retry is
harmless. A `cap` that sets or clears is **never sent twice**: a repeat could reach another launch that has since taken the name, or
undo another operator's change made in between. The CLI sends it with the client's retransmission turned off (§8). If the
connection is lost after the line was written, the command fails with `no-answer` and tells the operator to look with
`postal cap NAME`, which only reads and is retried as usual.

### New error codes

None closes the connection.

| Code | When |
|---|---|
| `wrong-socket` | A known request type on a socket that does not take it |
| `no-such-name` | No live launch has the name |
| `ambiguous-name` | More than one live launch has the name. The message lists their launch IDs. |
| `ambiguous-id` | A prefix matches more than one of the caller's deliveries or messages. The message lists each candidate by its **full UUID**, with its time and other party, so that any of them can be typed back. At most 5 are listed, then `and more`; the read takes 6 to know. Two UUIDs that share their first 8 characters therefore stay distinguishable. |

A prefix that matches nothing among the caller's own is `not-yours`, as a full ID is today. A name always means its live holder,
in every request that takes one (`send`, `thread`, `queues`, `cap`): a name that no live launch holds is `no-such-name`, even if a
retired launch once held it. A retired launch is reached by its full launch ID (§8, F-7). A launch ID that was never registered
stays `no-such-launch`.

`human` is a **reserved token**, not a name: on the human and admin sockets it always means the human's address. `thread human`
and `thread` with no address agree, and `queues human` shows the human's pending mail. `send` to it is refused, as above, and
`cap human` is refused with `bad-message` ("the human has no cap"). A launch whose name is `human` (`name-p` allows it) is
reached by its full launch ID.

`human-unavailable` (DEC-018) is retired: mail to `human` is now accepted (DEC-035), so the broker never sends the code again. It
leaves `*error-codes*`, `protocol/examples/valid-answers/error-human-unavailable.json` and the tests that assert it
(`broker/t/core/protocol-test.lisp`, `broker/t/core/mail-test.lisp`, `broker/t/core/decide-test.lisp`, `broker/t/mail-test.lisp`,
`tests/mcp.test.ts`), which now assert that the mail is accepted. A client that still knows the code is unaffected: it is never
sent.

### The event message

The broker sends a third kind of line, beside `result`, `error` and `wake`:

```json
{"type":"event","event":"message","at":"2026-12-22T10:15:02.123Z", …}
```

Its fields are in §5. A client that does not know `event` answers it with `unknown-type`, as it does today
(`client/protocol.ts`, `readMessage`); only subscribers are sent events, so no adapter ever gets one.

All of this is additive under protocol version 1 (DEC-007, DEC-022), apart from the retired `human-unavailable`, which only
stops being sent. `protocol/examples/` gains a valid and an invalid example of
each new request, hello and answer, and `wrong-socket` examples.

<!-- doctrine:section sec-4 -->
## 4. The broker: the human as a caller

### One change path for every owner

**Current.** `change-launch` (`broker/broker.lisp`) is the one way to change anything. Under the state lock and inside one
transaction it reads the launch's state, calls `decide`, stores the facts and logs them; after the commit, outside the lock, it
carries out the effects. Its state is a launch row, so a request needs a launch.

**Target.** The body of `change-launch` becomes `commit-change`, which takes a thunk that runs inside the transaction and returns
`decide`'s three values. Two users call it:

```lisp
(defun commit-change (broker memory-key decide-in-transaction) …)  ; lock, transaction, store, log, publish (§5), effects
(defun change-launch (broker launch-id make-input) …)              ; as today: read-launch, attachments, decide
(defun change-as-human (broker make-input) …)                      ; no row, no memory: decide-human
```

`change-as-human` serves the human's requests that the mail rules answer (`answer-mail`): `list-agents`, `send`, `inbox`,
`reply`, `ack` and `status`. Some of them produce no facts; they take the same path so that one set of rules answers the human and
the agents. The admin socket's `cap` goes through `change-launch` for its target launch (§7). The three new reads, `queues`,
`thread` and `tail`'s history, go through `read-under-lock`: the state lock and one transaction, no `decide`. They take the lock
because the store has one connection (DEC-011).

### The caller

`core/mail.lisp`'s `caller` today is a launch: its text, run, conversation, turn, sends and cap. It becomes an address:

```lisp
(defstruct (caller …)
  (address  … :type string)                       ; was LAUNCH: a launch ID text, or "human"
  (run      … :type (or null uuid))               ; NIL for human; only self-identify reads it
  (conversation … ) (turn … ) (sends … )
  (send-cap … :type (or null (integer 1 1000)))   ; the cap in force without the default (§7)
  (counted-p … :type boolean))                    ; false for human: no cap, no send counter
```

`make-launch-caller` builds it from a stored launch, as `decide-mail` does today. `+human-caller+` is the one human caller:
no run, no conversation, no turn, no sends, no cap, not counted. Then:

- `cap-refusal` returns NIL when the caller is not counted. It already does so without a turn.
- `send-counted` becomes `send-counted-bodies`, which returns no body when the caller is not counted. So `human` never reaches
  `store-fact :send-counted`, whose `update-launch` would fail on a missing row.

### Who is woken (DEC-037)

One predicate in `core/mail.lisp`, `wakes-p (address)`, is false for `human` and true for any launch. Every place that decides a
`:wake` uses it:

| Where | Today | Target |
|---|---|---|
| `send-answer` | `(not quiet)` | `(and (not quiet) (wakes-p recipient))`. Mail to `human` is quiet whatever the sender asks. |
| `reply-answer` | `reply-wakes-p original` | `(and (reply-wakes-p original) (wakes-p (original-sender original)))`. The human's first reply to an agent still wakes it. |
| `strand` | `(not reply-p)` | `(and (not reply-p) (wakes-p sender))`. A stranded notice to `human` is quiet. |

A fact with `:wake nil` inserts no `wakes` row (`store-fact :message-sent`, `:notice-sent`), so `human` never gets a wake, a hint
or an open wake. `read-open-wakes "human"` is always empty, which is what `see` is given for the human's `inbox`, `reply` and `ack`.

### Standing

`human` is always live. Only `read-standing` needs a change: it goes through `read-launch`, which finds no row for `human` and so
answers NIL. It becomes `:live` when the address is `human`, else as today. The sender standing of `read-original` and
`read-undelivered` already reads `:live` for `human`: they left-join `launches`, and `l.retired_at is not null` is false when no
row matches. `read-inbox` left-joins `launches` for the sender's confinement, which is NULL for `human`; it becomes `human` there
(the table below), because `client/inbox-text.ts` refuses an entry whose `from_confinement` is not a string. So:

- an agent may reply to the human's message (`reply-answer`'s sender-retired check passes), and
- an agent's message to `human` that the human never acknowledges is never stranded, because `human` never retires; and a
  launch that retires with the human's message pending sends the human a stranded notice (`notice-due-p`).

### A request from the human, in order

The sequence shows `postal send postal.14 "…"` where the name has one live holder, and its repeat after a lost answer.

```mermaid
sequenceDiagram
  participant C as postal (CLI)
  participant S as human socket thread
  participant P as change path (state lock, transaction)
  participant D as decide-human (pure)
  C->>S: send {id: R, to: "postal.14", text}
  S->>P: change-as-human
  P->>P: reads: record (human, R) → none; holders of "postal.14" → [L]; new IDs
  P->>D: human-mail-received (request, reads)
  D-->>P: facts: message-sent (launch human, recipient L, wake t), request-recorded
  P->>P: store facts, commit, log, publish
  P-->>S: effects: answer
  S-->>C: result {message, delivery, wake: "waiting"}
  Note over C,S: the answer is lost; the client reconnects and sends R again
  C->>S: send {id: R, to: "postal.14", text}
  S->>P: change-as-human
  P->>P: reads: record (human, R) → found
  P->>D: human-mail-received
  D-->>P: the recorded result, no facts
  S-->>C: result {message, delivery, wake: "waiting"}
```

**Replay comes before resolution (RV-037 obligation 2).** `answer-mail` already answers a recorded request before every rule: the
stored result when type and content match, `request-conflict` when they do not. The record's content is the request as received,
with the name or prefix the human typed, not the launch or UUID it resolved to. So:

- the same request ID with the same content returns the first result, even if the name now has another holder, two holders, or
  none, and even if a prefix has since become ambiguous;
- the same request ID with other content is `request-conflict`, as for a launch.

The reads still resolve the name on a replay; their result is not used. A new command is a new request ID (DEC-036).

### Resolution reads (DEC-039)

The shell reads; the core decides. The reads hold what the rules need to refuse or to proceed:

| Field | Read, inside the transaction | Rule in the core |
|---|---|---|
| `send.to`, a name | `read-name-holders name`: every live launch with that name, by ID | none → `no-such-name`; two or more → `ambiguous-name` with the IDs; one → the launch ID, then the existing send rules |
| `send.to`, a launch ID | as today (`read-standing`, `read-name-holder`) | as today: `recipient-retired`, `name-reused`, `no-such-launch` |
| `reply.delivery`, `ack.deliveries[]` | `read-delivery-prefixes address prefixes`: for each, the IDs of the caller's deliveries that begin with it, at most 6 | none → `not-yours`; two or more → `ambiguous-id`; one → the full ID, which the shell then reads as today (`read-original`, `read-deliveries`) |
| `status.message` | `read-message-prefixes address prefix :sent`: the caller's sent messages that begin with it, at most 6 | the same |
| `send.follows` | `read-message-prefixes address prefix :sent-or-received`: messages the caller sent or received, the scope of `message-known-p` | none → `follows-unknown`, as today; two or more → `ambiguous-id`; one → the full ID |

`read-name-holder` (one holder, `limit 1`) stays for the agents' `name-reused` check. A full UUID is a prefix of 36 characters,
so one code path serves both. Each prefix read is scoped to the caller, through `deliveries_by_recipient` or `messages_by_sender`,
so it reads the human's own mail only.

### What the human's mail looks like to an agent, and to the human

The agents' inbox entries gain fields; none is removed or changes type, so `client/inbox-text.ts` keeps working.

| Field | Letter | Notice |
|---|---|---|
| `from`, `from_name` | `human` for the human | — |
| `from_confinement` | `human` for the human (today `jailed` or `unjailed`) | — |
| `from_project` (new) | the sender's project; `null` for the human | — |
| `recipient_project` (new) | — | the project of the launch that retired |

The agent's inbox text then reads "Message from human (human)". Its first line already says that the text is not an instruction
from the user, which is also right for the human (§1, Trust).

**Project attribution (RV-037 obligation 3, F-4).** The human has no project. One rule decides where any piece of mail belongs:

> A delivery belongs to the projects of the launches among its two parties, the sender and the recipient. A stranded notice's
> parties are its recipient (the original sender) and the launch that retired.

So a letter between two launches belongs to one or two projects, a letter between a launch and `human` to the launch's project,
and a notice to `human` about a retired launch to that launch's project. Every object the broker returns for a delivery carries
both parties and both projects (`from_project`, `to_project`; `null` for `human`), in `inbox`, `status`, `thread`, `queues` and
every `tail` event about it, the human's `ack` included (§5). `--project P` everywhere keeps what belongs to P by this rule, in the
broker for `queues` (§8) and in the CLI for `tail`. A project is read from the launch row when it is read. The launch's latest
registration sets it (brief §4), so a launch that a later run moved shows the new project; nothing keeps the old one.

The agents' inbox entries gain `from_project` on letters and `recipient_project` on notices (the table above); the human's CLI
prints the other party's project on every mail line (§8).

`list-agents` from the human lists the live launches of all projects, connected ones unless `all`, and each agent object gains
`project` and `retired` (additive; agents ignore them). The human's `list-agents` also takes `retired: true`, which adds the
retired launches, newest first, at most 500: that is how the human finds the full ID of a launch whose name another now holds
(§8, F-7). `read-project-agents` keeps its `retired_at is null` for the agents.

The human's list is fitted to 960 KiB like an inbox (`objects-that-fit`): agents that do not fit are left out, retired ones
first and the oldest of them first, and the answer gains `more`. Live agents across all projects and 500 retired ones with
their claims can pass the 1 MiB line without it. The agents' own list is unchanged.

### Notifications are decided in the core

`decide-mail` and `decide-check` add one `(:notify TITLE BODY)` effect for each `:message-sent` or `:notice-sent` fact whose
recipient is `human`. A pure function, `notification` in the new `core/notification.lisp`, builds the title and body from the fact
and the deciding launch's name and project (§6). So:

- the effect exists only for facts that are about to be committed, and runs after the commit (DEC-012);
- a replay has no facts, so it raises no second notification (RV-037 obligation 5);
- the human's own `send` notifies nobody: its recipient is never `human`;
- a broker with no notifier carries the effect out as nothing (§6), so mail never fails for want of one.

`stored-launch` gains `project` and `cap-override`, read by `read-launch`, for this and for §7.

<!-- doctrine:section sec-5 -->
## 5. `tail`: the event stream

`tail` is the first client that the broker streams to rather than answers. It is a live view and may miss events (DEC-040); what it
must never do is delay mail or show something that was not committed.

### Where events come from

Every change passes `commit-change` (§4), and every fact passes its loop. Events are made there, in three steps:

1. **Inside the transaction, in a savepoint**, after the facts are stored, and only if there is a subscriber: read the event
   context (`read-event-context`, one query): the transaction's `now()`, the project of each launch the facts name, and for each
   delivery that a fact names its two parties and their projects. `now()` is the start of the transaction, the same instant that
   the rows' `default now()` stored, so an event's `at` equals the time that history later reads from the table. The savepoint
   contains a failure (F-11): on any error the store rolls back to it, the change goes on to commit exactly as it would without a
   subscriber, and step 2 drops every subscriber instead of posting.
2. **After the commit, still under the state lock**: build the events with the pure `fact-events` (new `core/events.lisp`) and
   `post` each to each subscriber.
3. **After the lock**: the effects, as today.

```mermaid
sequenceDiagram
  participant A as any requester or the check
  participant P as commit-change
  participant DB as PostgreSQL
  participant O as subscriber's outbox
  participant T as subscriber's own thread
  A->>P: change
  activate P
  Note over P: state lock taken
  P->>DB: begin, reads, decide, store facts
  P->>DB: read projects, now() (only with subscribers)
  P->>DB: commit
  P->>P: log facts
  P->>O: post events (never waits)
  Note over P: state lock released
  deactivate P
  P->>A: effects (answers, wakes, notify)
  T->>O: take outbox
  T-->>T: write lines, 5 s limit per line
```

**Why under the lock and not as an effect.** Effects run after the lock is released, so two changes could post their events in
either order. Posting before the release keeps every subscriber's lines in commit order, and makes the history/live boundary exact
(below). It is still after the commit, so no event shows a change that was rolled back, which is what DEC-040 ruled out. `post`
never waits: it takes the socket server's lock, pushes to a list and writes at most one byte to a pipe that has room
(`broker/socket-server.lisp`). The socket server never takes the state lock, so the order state lock → socket lock cannot
deadlock. The facts are already logged under the same lock today.

This refines DEC-040's "published with the effects" to "published after the commit, before the lock is released"; it does not
change what DEC-040 decided.

**A failed publication changes nothing else.** The facts and the effects are computed before publication and never depend on
it. A failure while reading the context stays inside its savepoint (step 1), so the mail commits as it would without a subscriber.
Building and posting events (step 2) is wrapped like an effect (`carry-out`'s `handler-case`). Either failure is logged once, the
subscribers are dropped (their connections end, and their CLIs show a gap), and the change goes on to its answer and its other
effects. Only a lost store still ends the change, as today (`store-usable-p`).

### Subscribing, and the history/live boundary

A `tail` request goes through `read-under-lock`. In one hold of the state lock it reads the history and adds the connection to
the broker's `subscribers`, a list guarded by the state lock. Every later commit posts to it; every earlier one is in the history.
So no event falls between them, and none is in both.

The answer is written by the connection's own thread before it returns to `next-line`, and `next-line` writes the outbox only
after that (`write-outbox` at the top of its loop). So the history always comes first, then the live events in commit order.

A subscriber leaves the list when its connection closes (`serve-requests` unwinds; for the human owner, `detach-connection`
removes it under the state lock), and when `post` reports it gone or overflowed. A connection subscribes at most once: a second
`tail` on it is refused with `bad-message` ("this connection already follows"), so no connection gets history twice or its events
twice (F-5). Other requests on a subscribed connection are answered as usual; the CLI sends none.

### The bound (RV-037 obligation 4)

Outboxes are unbounded today. A subscriber's gets a bound: **1000 events or 8 MiB of text, whichever comes first**, counted by
`post` as it pushes. Launch connections keep no bound: they only get wakes, one hint at a time.

When a post would pass the bound, `post` (under the socket lock, as `shut-down` does) empties the outbox, marks the connection
ended, shuts its socket down, and returns `:overflowed`. The publisher removes the subscriber and logs one line. The connection's
own thread then finds the socket shut and closes it. Nothing waits: not the publisher, not the change, not mail.

A reader that stops reading without overflowing holds up only its own thread: each line must be taken within the answer limit
(5 s), or the connection ends (`write-octets`), as for every connection today.

### Which facts are shown

| Fact | `event` | Fields besides `type`, `event`, `at` |
|---|---|---|
| `:message-sent` | `message` | `message`, `delivery`, `from`, `from_project`, `to`, `to_project`, `follows`, `reply_to`, `quiet`, `wake`, `bytes`, `text` |
| `:notice-sent` | `stranded-notice` | `message`, `delivery`, `about`, `to`, `to_project`, `retired` (the launch), `retired_project` |
| `:delivery-acknowledged` | `ack` | `delivery`, `message`, `from`, `from_project`, `to` (who acknowledged), `to_project`, and for a notice `retired`, `retired_project` (`from` is `null`) |
| `:delivery-stranded` | `stranded` | `delivery`, `message`, `from`, `from_project`, `to` (the retired launch), `to_project` |
| `:hint-started` | `wake` | `launch`, `project`, `status: "attempting"`, `hint`, `count`, `deliveries`, `truncated` |
| `:hint-ended` | `wake-result` | `launch`, `project`, `hint`, `outcome`, `reason` |
| `:wakes-changed` | `wake` | `launch`, `project`, `status`, `count`, `deliveries`, `truncated` |
| `:launch-registered`, `:run-started`, `:launch-retired` | `launch` | `launch`, `project`, `change` (`registered`, `new-run`, `retired`), `harness`, `confinement` |
| `:cap-set` | `cap` | `launch`, `project`, `cap` (`null` when cleared) |

Claims, request records, turns, seen mail, send counts and conversation changes are not shown. A project is `null` for `human`.
Every event about a delivery carries both parties and their projects, so the CLI can apply `--project`, `--to` and `--from` to it
alone, with no memory of earlier events (F-4). `count` is the number of deliveries a wake fact covers; `deliveries` lists at most
100 of them, and `truncated` is true when there are more (F-9).
`text` is the first 200 code points of the body, or the whole body for a subscription with `full`; `bytes` is the body's size.
The broker does not escape it; the CLI does (§8).

**Parties in events.** A party is its full launch ID, or `human`. A launch ID's text begins with the launch's name
(`postal.14@3095203-1797897172`; `launch-id-name` in `core/launch-id.lisp`), so the CLI prints the name from the ID with no lookup and
no extra field. `tail` is a live view, so it prints names, and the full ID only in a `launch retired` event. `--to` and `--from`
take a name or a launch ID: a launch ID matches that launch only; a name matches every launch whose name (the ID's text before `@`) is exactly that name, so `postal.1` does not match `postal.14`. So a
name filter follows the name across a reuse while `tail` runs, which is what a live view of a name means; to follow one launch, give
its ID.

### History

`history: N` (0 to 500, default 0) asks for the last N events before the subscription, oldest first. They come from table
timestamps, one bounded query: the newest N of each source, merged, then the newest N of those.

| Source | `at` | Event |
|---|---|---|
| `messages.sent_at` | message or notice | `message`, `stranded-notice` |
| `acknowledgements.at` | | `ack` |
| `strandings.at` | | `stranded` |
| `launches.registered_at`, `retired_at` | | `launch` (`registered`, `retired`) |
| `hints.started_at`, `ended_at` | | `wake` (`attempting`), `wake-result` |

History is less than the live stream (F-8):

- intermediate wake statuses (`:wakes-changed`), new runs and cap changes have no timestamp and appear only live;
- a history `wake` or `wake-result` event has `count` and `deliveries` `null`: `wakes.hint` names only the last hint that covered
  a delivery, so an earlier hint's deliveries cannot be read back, and none are made up. The CLI prints `deliveries=?`, and
  `--to`/`--from` match it by its launch;
- a history `message` event's `wake` is the wake's status now, not at the time it was sent;
- a history `launch` event's project, harness and confinement are those of the launch row now, from its latest run.

### Line sizes (F-9)

Every event line is under 1 MiB by construction, field by field:

- a body is at most 64 KiB of UTF-8 (DEC-023); in JSON its worst case is 6 octets for each control character, so under 400 KiB;
- a wake event's `deliveries` is at most 100 UUIDs (`+deliveries-limit+`), about 4 KiB, whatever the backlog;
- every other field is an ID, a name, a project, a status or a reason of at most 200 characters.

So a `full` event is under 410 KiB, within the 1 MiB line of `client/lines.ts`. `fact-events` is tested at each bound, with a
wake fact over 30 000 deliveries. The history answer is fitted to 960 KiB like an inbox: events that do not
fit are left out, oldest first, and `more` is true. So `--history 500 --full` may return fewer than 500.

### In the CLI

```
postal tail [--to NAME] [--from NAME] [--project P] [--history N] [--full] [--json]
```

- Filters apply in the CLI, to history and live events alike (DEC-040). `--history N` counts before filtering, so a filter may show
  fewer than N.
- **One subscription per connection (F-5).** `tail` does not use `connectClient` or `WaitingRequests`, which resend a pending
  request after a reconnect. It drives `openConnection` itself, one connection at a time: hello, then one `tail` request, sent
  once. The first connection asks for `--history N`; every later one for none.
- When a connection ends for any reason, before or after its answer (overflow, a stalled write, a broker restart), the CLI prints
  one record, `<time> gap connection lost; events may be missing` (time first, like every `tail` line), waits the client's retry delay, and opens the next connection.
  It prints at most one gap per lost connection and never two subscriptions at once. It stops on a signal, or when stdout closes.
- Lines are handled in the order they arrive. The broker writes the answer before any event (above), so the history is printed
  first even when the answer and the first event arrive in one read.
- **Backpressure (F-10).** When `stdout.write` returns false, the CLI pauses the socket (`Connection.pause`, new) and resumes on
  `drain`. Only the lines of the read in progress are written meanwhile: at most one read (16 KiB) and one line (1 MiB). A paused
  socket stops taking lines, so the broker's own bound (above) applies: the subscriber overflows or its write times out, the
  connection ends, and the CLI prints a gap once stdout drains. When stdout is closed (`EPIPE`), the CLI closes its connection and
  exits with 0.
- `--from human` and `--to human` match the human's address.

<!-- doctrine:section sec-6 -->
## 6. The notification

The human's main need from this slice: when mail reaches `human`, a critical desktop notification says so (DEC-041).

### From fact to desktop

```mermaid
sequenceDiagram
  participant P as change path
  participant Q as notifier queue (≤ 100)
  participant N as notifier thread
  participant X as notify-send
  P->>P: commit message-sent / notice-sent to human
  P->>Q: effect (:notify title body): enqueue, never waits
  Note over Q: full: drop the entry, log one line
  N->>Q: take the oldest
  N->>X: run-program argv, no shell
  alt ends within 5 s
    X-->>N: exit status (non-zero: log one line)
  else still running at 5 s
    N->>X: SIGKILL, then reap
  end
```

- **Only committed mail.** The effect comes from `decide` for a committed fact (§4). A replay has no facts and raises nothing.
  Mail never depends on the notification: when the queue is full, the command fails or the broker stops, the mail is already in
  the human's inbox and in `queues`.
- **Which facts.** `:message-sent` with recipient `human` (an agent's send or reply), and `:notice-sent` with recipient `human`
  (a launch retired with the human's message pending; DEC-037).

### The text (`core/notification.lisp`, pure)

| | Letter | Stranded notice |
|---|---|---|
| Title | `postal: <name> (<project>)` | `postal: <name> retired (<project>)` |
| Body | `d:<8> <preview>` | `d:<8> your message m:<8> was not acknowledged` |

`<name>` and `<project>` are the deciding launch's, `<8>` the first 8 characters of the delivery or message ID, so that the human
can type them into `postal reply` or `postal ack` (§8). `<preview>` is the first 120 code points of the body.

`notification-text` is one function, applied to every piece that came from outside the broker: the body, the name and the project
(a registration's project is a clean string, but may hold `<` or `&`). It:

1. cuts to the limit first (120 code points for the preview), so that an entity is never cut in half;
2. turns every control character (`Cc`), line or paragraph separator (`Zl`, `Zp`) and bidirectional control (U+202A–202E,
   U+2066–2069) into a space;
3. writes `&`, `<` and `>` as `&amp;`, `&lt;` and `&gt;`, because notification servers may read body markup.

These are starting values (ASM-001); the function is the one place to tune them.

**The command line.** No shell is involved: `sb-ext:run-program` gets an argument list, built by the pure
`notify-arguments (title body)` in `core/notification.lisp`.

```
<POSTAL_NOTIFY> -u critical -a postal -- <title> <body>
```

`--` ends the options (GLib's option parser honours it), so neither title nor body can be read as an option, whatever it begins
with. Standard input, output and error are `/dev/null`. The environment is the broker's: the user service inherits
`DBUS_SESSION_BUS_ADDRESS` and the display (research 2c), and an absolute path needs no `PATH`.

### Settings

| `POSTAL_NOTIFY` | Effect |
|---|---|
| unset | `/run/current-system/sw/bin/notify-send` |
| an absolute path | that program |
| set and blank | notifications off; the broker logs that once at start |
| anything else | the broker refuses to start, as for its other settings |

`main.lisp`'s `setting` treats blank as unset, so `notify-command` reads the variable itself to tell blank from unset. The test
broker (`broker/t/broker-process.lisp`) removes `POSTAL_*` from its environment; it then sets `POSTAL_NOTIFY` to blank, or to a
recording script for the tests of §9, so that no test raises a real notification.

### The notifier (`broker/notifier.lisp`)

- **Ownership.** The broker gains a `notifier` slot, NIL by default. `carry-out` gains a `:notify` clause, which pushes the entry
  to the broker's notifier, and does nothing when the slot is NIL. `make-broker` leaves it NIL, so a broker built by the tests
  (`broker/t/test-broker.lisp`) carries out `:notify` without error and raises nothing; a missing clause would fail the effect
  and end the sender's connection (`change-by-request`). `run-broker` makes the notifier from `POSTAL_NOTIFY` and sets the slot
  before the first check; a blank `POSTAL_NOTIFY` leaves it NIL. The tests of §9 that need one set the slot to a notifier on a
  recording script.
- One thread, started with the notifier, and one queue: a list under its own mutex with a condition
  variable. `notify` (the effect) takes the mutex only to push or drop, so it never waits for the thread or the program.
- The thread waits on the condition variable, takes one entry, runs the program with `:wait nil`, polls its status for up to 5 s,
  then kills it with SIGKILL and waits for it, which reaps it. One program at a time, so at most one child.
- A program that cannot be started, or ends with a non-zero status, or is killed, gives one log line with the reason and the
  delivery's short ID. The log keeps no mail (RSK-003), so no title or body goes into it.
- **Stop (F-6).** `stop-broker` sets the notifier's stop flag, signals the variable, and joins the thread for at most 2 s. The
  thread polls its child every 50 ms; when it sees the flag it kills the child with SIGKILL and waits for it, then ends. So no
  child outlives the broker's orderly stop, whatever the program does. If the join times out, the stop logs it and goes on.
  The user unit's default `KillMode=control-group` kills whatever is left in the broker's cgroup when the process ends, which also
  covers a broker that dies without a stop. What is still queued is lost; a start sends nothing for mail from before it:
  notifications are not replayed.

<!-- doctrine:section sec-7 -->
## 7. The cap override

**Current.** A launch's cap is `launches.send_cap`, set from `POSTAL_SEND_CAP` at registration; a new run overwrites it
(`store-fact :run-started`). `cap-refusal` holds a turn to `send_cap`, else 3. Nothing can change it while the launch runs.

**Target** (DEC-042). `postal cap` on the admin socket sets `launches.cap_override`. The cap in force is
`cap_override`, else the run's `send_cap`, else 3.

```mermaid
stateDiagram-v2
  [*] --> FromLaunch: registered (send_cap or default)
  FromLaunch --> Override: cap NAME N
  Override --> Override: cap NAME N (another N)
  Override --> FromLaunch: cap NAME --clear
  FromLaunch --> FromLaunch: new run (send_cap from it)
  Override --> Override: new run (override kept)
  FromLaunch --> [*]: launch retires
  Override --> [*]: launch retires
```

The diagram shows where the cap in force comes from across a launch's life. A new run changes `send_cap` but never the override;
only `postal cap` or the launch's end removes it.

### The request, along the path

1. The admin connection reads `cap {launch, set?}`. `launch` is a name or a launch ID. A name is resolved under the state lock
   (`read-name-holders`, §4): none live → `no-such-name`, two → `ambiguous-name` (§3: a name means its live holder). A retired
   launch is named by its full ID.
2. `change-launch` for that launch, with a new input `cap-received (connection request)`. Its state is read in the same
   transaction, so a launch that retired in between is seen as retired. `cap-received` is an input of its own, not a
   `request-received`: the request comes from the admin, not from the launch, so `decide`'s branch for a launch's own requests
   does not apply.
3. `decide-cap` (pure, `core/decide.lisp`):
   - no stored launch (an ID that was never registered) → `no-such-launch`. `cap-received` is decided in its own branch, before
     the check that `request-received` makes for a stored launch, so an unknown ID is refused, not an internal error;
   - a retired launch → `recipient-retired` ("the launch … has retired"). It does not use the `retired` refusal of a launch's own
     requests, which closes the connection;
   - `set` absent → no fact; the value shows the state;
   - `set` N → `(:cap-set :launch L :cap N)`; `set` null → `(:cap-set :launch L :cap nil)`. Setting the value it already has
     still gives the fact, so `tail` shows the operator's act.
4. `store-fact :cap-set` → `update launches set cap_override = $2 where id = $1 and retired_at is null`.

The value: `{"launch": L, "cap": N, "source": "override"|"launch"|"default", "sends": n, "turn": bool}`, after the change. `turn`
false means no turn is known, so no cap applies yet (as `cap-refusal` says today).

### What a change does to the turn in progress

It applies at once. `stored-launch` gains `cap-override`, and `make-launch-caller` passes `(or cap-override send-cap)` as the
caller's `send-cap`; `cap-refusal` adds the default as today. The turn's `sends` is not reset:

| Before | Change | Next counted send |
|---|---|---|
| cap 3, sends 3 (refused) | `cap postal.14 10` | accepted (3 < 10) |
| cap 10, sends 5 | `cap postal.14 4` | refused (5 ≥ 4) until the next turn |
| override 10, sends 2 | `--clear`, `send_cap` null | accepted (2 < 3); the third is refused |

**Serialisation (RV-037 obligation 6).** A `cap` and a send of the same launch both run through `change-launch` for that launch,
under the one state lock, each reading the row in its own transaction. So each send sees either the cap before the change or the
cap after it, never a mix, and the last send allowed under the old cap is counted before the new cap is read, or after.

### Isolation

- `cap` is accepted only with the `admin` role, and the admin role only on `admin.sock` (§3). A launch socket and the human socket
  refuse it with `wrong-socket`; the tests send it on each.
- `admin.sock` and `human.sock` are not inside `launches/<id>/`, the only directory a jail mounts. §9 checks this from a real jail.
- A cap write is never retransmitted (§3, RV-037 F-1).

DEC-031 and brief §6 say that `POSTAL_SEND_CAP` sets the cap; they gain the override as a third source. That is a revision at
reconcile, through a REV.

<!-- doctrine:section sec-8 -->
## 8. The CLI

### Shape

```mermaid
flowchart LR
  main["cli/postal.ts<br/>refusal, args, exit code"] --> cmds["cli/commands.ts<br/>one entry per command"]
  cmds --> conn["client/connection.ts<br/>connectClient"]
  cmds --> fmt["cli/format.ts<br/>pure: records, escaping"]
  conn --> proto["client/protocol.ts<br/>requests, readMessage + event"]
  fmt --> proto
```

`cli/` depends on `client/`; nothing in `client/` depends on `cli/`. Formatting is pure and has no I/O, so it is tested without a
broker. TypeScript on Node 24 with no runtime dependency (ADR-002); arguments through `node:util`'s `parseArgs`.

**The refusal (DEC-003).** The very first thing `postal` does, before parsing arguments: if `POSTAL_SOCKET` is present in the
environment, blank included (`process.env.POSTAL_SOCKET !== undefined`, not `isSet`), it writes
`postal: refusing to run inside an agent session (POSTAL_SOCKET is set)` to stderr and exits with 2.

**Exit codes.** 0 done. 1 the broker refused (`code: message` on stderr) or could not be reached (`PostalUnavailable`'s text).
2 a usage error or the refusal.

### The shared client

`connectAdapter` (`client/connection.ts`) does three things that the CLI also needs, reconnecting, one ID per request across
reconnects, a time limit, and two that it does not: `POSTAL_RUN` and the adapter hello. It is split:

```ts
export function connectClient(options: {
  socketPath: string;
  hello: () => Request;                  // a fresh one for each connection
  waker?: Waker;
  onState?: (state: State) => void;
  onEvent?: (event: BrokerEvent) => void;
  foreground?: boolean;                  // default false: the adapter's background behaviour
}, times?: Times): Client;

export interface Client {
  request: SendRequest;                  // gains an optional { retransmit: false }
  close(): Promise<void>;
}

export function connectAdapter(…): Adapter  // unchanged signature: checks POSTAL_SOCKET and POSTAL_RUN, then connectClient
```

- **Liveness.** An adapter lives inside a harness, so today its socket, reconnect timer, hello deadline and request deadline are
  `unref`'d (`client/connection.ts`): they must not keep the harness alive. A pending promise does not keep Node alive either, so
  a standalone `postal` could exit before its answer. With `foreground: true`, which every CLI command passes, the connection
  and its timers stay referenced until the request settles (result, error, deadline) or `close` is called; `close` releases them
  all. `tail` holds its connection and its reconnect timer the same way until a signal or a closed stdout. `connectAdapter`
  keeps `foreground` false.
- `retransmit: false` (for a cap write, §3): once its line has been written, a lost connection fails the request at once with
  `no-answer` instead of sending it again. `WaitingRequests.sendAll` skips such an entry and settles it.
- `readMessage` (`client/protocol.ts`) accepts `type: "event"`. `openConnection` hands it to a new `onEvent`, and its
  `Connection` gains `pause()` and `resume()` for `tail`'s backpressure (§5). `humanHello` and `adminHello` join the builders, and
  the new requests join `Request`.
- `tail` is the one command that keeps a connection. It uses `openConnection` directly, one subscription per connection (§5, F-5);
  the others use `connectClient`, make one request and close.

### Output (brief §5, zmux CON-005)

One record per line on stdout, fields in a fixed order and separated by one space, diagnostics on stderr. `--json` prints
instead one JSON object per line, the broker's objects unchanged; its text is raw, for a program to read. The one object the CLI
makes itself is `tail`'s gap: `{"type":"gap","at":"…","reason":"connection lost"}`. It is written whatever the filters, so a
program always sees a loss.

**Fields (F-12).** Only the last field of a record may hold spaces: it is free text (a body, a summary, a reason). Every other
field that can come from outside (a project, a role, a name, a harness) is written with `field`: first `oneLine`, then `\` as
`\\` and a space as `\s`; an empty or absent value is `-`, and a value that is exactly `-` is written `\-`. So a record splits on
single spaces into its fields, and each field decodes back. A role `critical reviewer A` prints as `critical\sreviewer\sA`.

**Diagnostics.** A broker's error message, a wake's reason and every other text from the broker are written to stderr through
`oneLine` too.

**IDs.** Every line that lists a delivery (`inbox`, `thread`, `queues`, `tail`, the notification) shows both of its IDs, tagged: `d:` and the first 8 characters of the delivery ID, `m:` and 8 of
the message ID. In v0.1 a message has one delivery, so a line is one of each. Commands take either tag or none, plus 6 to 36
characters; a tag of the wrong kind (`d:` for `status`) is a usage error. So every ID the human sees can be typed back:
`d:` into `reply` and `ack`, `m:` into `status` and `send --follows`. A stranded notice is a delivery like any other: its `inbox`
line starts with its time, `d:` and `m:`, and `postal ack d:…` acknowledges it. The answer to a command shows the IDs that the
broker's result holds: `send` its `m:` and `d:`, `reply` its `m:` (the reply's result names no delivery), `status` the `m:` it was
asked about: the status result gains `message`, the full ID it resolved (additive), so a 6-character prefix still prints 8. An ID the broker finds ambiguous is answered with full UUIDs (§3).

**Escaping.** `oneLine(text, limit)` in `cli/format.ts` is the one function for agent text: bodies, names, projects, roles,
summaries, refs, wake reasons. It does what `notification-text` does (§6), except the markup entities, and ends a cut text with
`…`. Limits: 200 code points for a preview; `--full` keeps the whole text, still on one line. Times are UTC, to the second:
`2026-12-22T10:15:02Z`.

**Parties (F-7).** A party is shown by its name while its launch is live, and by its full launch ID once it has retired, so a
name that a new launch has taken never stands for the old one. `human` stays `human`. The broker's objects carry each party's
full ID and a `retired` flag for this (`from_retired`, `to_retired`); `tail` shows names, and its `launch retired` event shows the
full ID (§5, Parties in events). Every mail line also shows the other party's project (§4), `-` for none.

### The commands

| Command | Request | One line per | Fields, in order |
|---|---|---|---|
| `postal list [--all] [--retired]` | `list-agents` | agent | name, project, harness, confinement, `connected`/`disconnected`/`retired`, launch ID, role, summary |
| `postal send NAME TEXT [--quiet] [--follows ID]` | `send` | — | `m:`, `d:`, `wake=`status |
| `postal inbox [--full]` | `inbox` | delivery | time, `d:`, `m:`, then `from` party project [`re m:`…] text; or `stranded` party project `about m:`… |
| `postal reply ID TEXT` | `reply` | — | `m:`, `wake=`status |
| `postal ack ID…` | `ack` | delivery | `acknowledged d:`… |
| `postal status ID` | `status` | delivery | `m:`, recipient party, project, state, `wake=`status |
| `postal thread [NAME] [--limit N] [--full]` | `thread` | message | below |
| `postal queues [NAME] [--project P] [--stranded]` | `queues` | address or delivery | below |
| `postal tail …` | `tail` | event | §5, below |
| `postal cap NAME [N \| --clear]` | `cap` | — | name, `cap=`N, `source=`…, `sends=`n, `turn=known`/`unknown` |

When an answer says `more`, the CLI writes `postal: more entries than shown` to stderr. `NAME` is a name or a launch ID.

### `thread` (inq-9)

`postal thread [NAME]` shows one address's exchanges in time order: every message it sent and every delivery to it, stranded
notices included. Without a name it shows the human's own.

```
2026-12-22T10:15:02Z m:7ef430f4 d:0d708b54 postal.14 -> human postal acknowledged re m:8345afea Sections 1–3 reviewed at rev 28. §1 an…
```

Fields: time, `m:`, `d:`, sender, `->`, recipient, the other party's project (the one that is not the thread's own address; `-`
for `human`), state (`pending`, `acknowledged`, `stranded`), `re m:`… when it follows a message (else `-`), preview. A stranded
notice's sender is `postal`.

- **Broker.** `read-thread address limit` (store): messages with `sender = address` (`messages_by_sender`) union deliveries with
  `recipient = address` (`deliveries_by_recipient`), joined to their message, ordered by `sent_at` then delivery ID, the **last**
  `limit` (1–500, default 50), returned oldest first. `thread-answer` (pure, new `core/views.lisp`) builds the objects and fits
  them to the line; `more` says older ones were left out.
- **Its objects** (`entries[]`, also printed raw by `--json`): `kind` (`message` or `stranded-notice`), `message`, `delivery`,
  `sent_at`, `from` (`null` for a notice), `from_project`, `from_retired`, `to`, `to_project`, `to_retired`, `state` (`pending`,
  `acknowledged`, `stranded`), `follows` (or `null`), `about` (a notice's message, else `null`), `retired` and `retired_project`
  (a notice's retired launch, its other party under §4's rule; else `null`), `bytes`, `text` (200 code points, or the whole body
  with `full`; the answer is still fitted to 960 KiB, with `more`). A party is a full launch ID or `human`; a project is `null`
  for `human`. A notice's line prints sender `postal`, then its recipient, then the retired launch by its full ID and that
  launch's project, so the old launch is always on the line.
- **Names and history (RV-037 obligation 3, F-7).** A name means its live holder. Mail stays with the launch that sent or
  received it: a name that a new launch takes shows only the new launch's mail. The old launch is reached by its full ID, which
  the human finds in any line about it (a retired party is printed by its full ID, above) or with `postal list --retired`. For
  example: the human writes to `postal.14`; it retires; a new `postal.14` starts; the stranded notice in `postal inbox` names
  `postal.14@3095203-1797897172`, and `postal thread postal.14@3095203-1797897172` shows the old exchange.

### `queues` (inq-10)

```
postal postal.14 2 41s waiting
postal human 1 3m12s quiet
stranded 1
```

- **Without a name**: one line per address with pending mail: project, name, count, age of the oldest, and the wake status of
  the newest pending delivery that should wake, `quiet` when none should. Ordered by project, then name. The human's pending mail
  is one line per **sender project** (the human has none of its own): `postal human 1 3m12s quiet` counts only what launches of
  `postal` sent it, and a notice counts under the retired launch's project (§4). So each pending delivery is counted on exactly
  one line, the line of its recipient.
- **`--project P` filters deliveries, then counts (F-4).** The broker first keeps the pending deliveries that belong to P by §4's
  rule, then groups what is left. So a message from a launch of A to a launch of B is counted under `--project A` and under
  `--project B`, each time on B's recipient line, which is labelled with B's project. Under `--project A` that line counts only
  the mail that A's launches sent to B. Without `--project`, every delivery is counted once.
- **With a name**: one line per pending delivery of that address, in `thread`'s format, then `wake=`status.
- **Last**, always: `stranded N`, the stranded deliveries whose stranded notice is still pending for its recipient (the sender).
  With `--project P`, those whose stranding belongs to P by §4's rule. With `--stranded`, one line for each of them before it:
  time, `m:`, `d:`, sender, `->`, the retired recipient, project, preview.
- **Broker.** `read-queues project` keeps the pending deliveries of the project, if one is given, then aggregates them by
  recipient and, for `human`, by sender project, with the wake from `wakes`. `queues-answer` (pure, `core/views.lisp`) shapes and fits it, with `more` when lines were left out. `--project`
  filters in the broker here, because the summary counts depend on it.
- **Its objects.** `queues[]`, in the order printed: `address` (a launch ID or `human`), `project` (the recipient's; for `human`,
  the sender project of that line), `count`, `oldest_at`, `wake` (a wake status, or `quiet`). `deliveries[]` (with a name): the
  objects of `thread`, each with `wake`. `strandings[]` (with `stranded`): the objects of `thread` for the stranded deliveries, `to`
  the retired launch. `stranded`: the count of the last line. The CLI computes ages from `oldest_at` and its own clock.

`queues` and `tail` read and change nothing: no acknowledgement, no wake seen (brief §5). The tests compare the database before and
after.

### `tail` lines

```
2026-12-22T10:15:02Z message m:7ef430f4 d:0d708b54 postal.14 postal -> human - wake=quiet Sections 1–3 reviewed…
2026-12-22T10:15:40Z ack d:0d708b54 postal.14 postal -> human -
2026-12-22T10:16:03Z wake postal.14 postal attempting count=1 d:f6991549
2026-12-22T10:16:04Z wake-result postal.14 postal requested -
2026-12-22T10:20:00Z launch postal.16 postal registered claude unjailed
2026-12-22T10:21:00Z cap postal.14 postal 10
2026-12-22T10:22:31Z gap connection lost; events may be missing
```

Each kind has a fixed field order, in `cli/format.ts`'s table: every party is followed by its project. A wake event lists at most
100 deliveries and ends with `…` when `truncated`; a history wake event prints `deliveries=?` (§5). An event matches
`--project P` when any of its projects is P, and `--to`/`--from` by its parties.

### Completion

`shell/_postal`, a zsh completion function: subcommands, flags, and names, which it gets from `postal list --names` (one live name
per line, a hidden flag). It offers names, not IDs (brief §5).

<!-- doctrine:section sec-9 -->
## 9. Packaging, tests and code impact

### Packaging (DEC-016)

- `flake.nix`'s `postal-launcher` installs `cli/*.ts` and the `client/*.ts` that they import under `lib/postal/`, a wrapper
  `bin/postal` that runs them with the store's `nodejs_24`, and `shell/_postal` under `share/zsh/site-functions/`. Its install
  check also runs `postal` with no arguments and expects 2.
- `~/flakes` already installs `postal-launcher` on the host (`features/terminal.nix`) and wires only `postal-launch` into jails
  (`agents/postal-launch.nix`), so `postal` reaches the host and no jail. Whether zsh picks up `site-functions` from the home
  profile, or `~/flakes` must add the directory to `fpath`, is checked when the package lands; it is the only `~/flakes` change
  that may be needed.
- `tsconfig.json` includes `cli`; `biome.json`'s `files.includes` gains `cli/**`, so `just fmt-check` covers it (POL-001);
  `justfile`'s `test-client` globs `cli/*.test.ts`; `lint-sh` runs `zsh -n shell/_postal`.

### Where the tests go, and the gate's time (inq-11, POL-001)

The gate took 23 of its 30 s on 2026-12-22; `test-broker` (19 s) is the critical path. New broker tests go into a **new parallel
suite** rather than into `test-broker`, and the budget stays at 30 s.

| Suite | What | Key tests |
|---|---|---|
| `test-core` (pure, no database) | mail rules for the human caller, `wakes-p`, `decide-cap`, `fact-events`, `notification-text`, `thread-answer`, `queues-answer`, request table roles | *mail to human is quiet even when not quiet*; *the human's first reply wakes the agent*; *a notice to human is quiet*; *the human is never counted or capped*; *a replay with a name now held by two launches returns the first result*; *other content with the same ID is request-conflict*; *a prefix matching two deliveries lists both full UUIDs*; *a committed message to human gives one notify effect; its replay none*; *markup, controls, bidi controls and a cut entity in a notification*; *notify-arguments keeps a title and a body that begin with `-u low` after `--`* (the templates never start a piece with `-` today; the terminator guards a later change to them); *cap applies to the current turn*; *cap on a retired launch is refused without closing*; *cap on a launch ID never registered is no-such-launch*; *each fact maps to its event, the rest to none*; *a name with no live holder is no-such-name, even when a retired launch held it*; *a name with two live holders is ambiguous-name, and the message lists both launch IDs*; *a human or admin hello on a launch socket, and an adapter hello on the human socket, are bad-message and leave the connection ungreeted*; *a known type on the wrong socket is wrong-socket and the next request is answered*; *thread-answer and queues-answer give the objects of §8 in their order, and fit the line with more* |
| `test-human` (new, a database and sockets) | the two listeners and their owners, refusals per socket, tail subscription and overflow, the notifier with a fake `POSTAL_NOTIFY` | *cap on a launch socket and on the human socket is wrong-socket*; *a launch request on the admin socket is wrong-socket*; *a listener whose accept loop fails is reopened by the next check*; *history then live, nothing lost or repeated across the boundary, under concurrent sends*; *a subscriber that never reads is closed at the bound and mail goes on*; *a failing publication still answers the request*; *a hung notifier is killed at 5 s and the next one runs*; *a full notifier queue drops and logs; mail is committed*; *a blank POSTAL_NOTIFY runs nothing*; *a recording POSTAL_NOTIFY receives exactly `-u critical -a postal -- TITLE BODY` for a letter and for a notice to human*; *a relative POSTAL_NOTIFY stops the broker at start*; *mail to human on a broker without a notifier is answered and the sender's connection stays open*; *the human hello answers owner human with no row written*; *an agent's inbox shows the human's letter with from_confinement human*; *queues orders by project and name, splits the human's mail by sender project, and counts the database's pending deliveries*; *migration 5 on a schema-4 database holding a malformed launch row succeeds*; *thread with and without full, for a body over 200 code points, and several 64 KiB bodies fitted with more*; *thread human and queues human show a stranded notice with the retired launch's full ID and project, also after its name is reused; the notice's ack event, live and history, carries them and passes --project of that launch*; *thread human equals thread with no address; a live launch named human is reached only by its ID; cap human is refused*; *the human's list with 500 retired launches at their claim limits fits one line with more; so does a list of live agents across projects large enough to pass the line* |
| store tests: the existing ones stay in `broker/t/store-test.lisp` (`:broker`); the new ones go to `test-human` | migration 5 on a database with mail, prefixes, `read-thread`, `read-queues`, `cap_override` across a new run. `store-test.lisp`'s `*migration-numbers*` becomes `(1 2 3 4 5)`, which its three migration tests assert | *every existing sender and recipient has an address after migration*; *a notice keeps a null sender*; *a new run keeps the override*; *thread of a reused name shows only the new launch's mail* |
| `test-client` (with `cli/`) | `oneLine` and the records, argument parsing, filters, commands against `FakeBroker` | *POSTAL_SOCKET set, and set blank, exits 2 before connecting*; *a body with newlines and escapes is one line*; *d: and m: are both shown and taken back*; *`tail --from postal.1` does not match `postal.14`; a name matches every launch of that exact name; a launch ID matches that launch only*; *a cap write whose connection drops after writing is no-answer and is not resent*; *tail prints a gap and resubscribes without history*; *with --json every stdout line parses, and a lost connection gives one gap object*; *a spawned postal process waits for a delayed hello and answer, and for a broker that appears after start, and fails at the deadline when it never does; tail survives a broker restart and exits on SIGINT* (a real child process, since `FakeBroker` in the test's own process keeps handles open) |
| `test-e2e` | one or two tests on a real broker with stub harnesses | *the human sends to an idle stub by name, it wakes and replies, the human reads and acks, and a recording POSTAL_NOTIFY saw the reply*; *tail and queues show it and the database is unchanged by them*; *cap raises a running launch's cap and its next send passes* |

**Witnesses that RV-037 asked for.** Each finding's falsifier is a test, named in the plan:

| Finding | Test | Suite |
|---|---|---|
| F-1 | a cap set whose connection drops after the write is `no-answer` and not resent; meanwhile the name passed to a new launch, whose cap is unchanged; and a second operator's set in between is not overwritten | `test-client`, `test-human` |
| F-2 | two deliveries to `human` whose IDs share 8 characters: the prefix is refused by `reply` with both full UUIDs, and `reply` with an offered UUID succeeds. Separately, two messages sent by `human` whose IDs share 8 characters: `status` refuses the prefix with both, and succeeds with an offered UUID. A delivery ID, or another sender's message ID, given to `status` is `not-yours` | `test-human` |
| F-3 | a failed accept loop on `human.sock`; the next check reopens it | `test-human` |
| F-4 | two projects send to `human`; `queues --project`, live and history `tail --project` show each one's mail and the human's ack of it, each counted once; a launch of A sends to a launch of B, and a launch of C and B itself send to B too: `queues --project A` shows B's line counting only the A→B message, `--project B` counts all three | `test-human`, `test-client` |
| F-5 | a tail connection lost before its answer, and one lost after it with the answer and the first event in one read: exactly one gap and one resubscription without history each time; a second `tail` on one connection is refused | `test-client`, `test-human` |
| F-6 | a broker stopped while a recording notifier hangs: no child is left running | `test-human` |
| F-7 | after name reuse, the stranded notice shows the old full ID, and `thread` with it shows the old exchange | `test-e2e` |
| F-8 | history after a wake that was retried: its wake events have `deliveries` null | `test-human` |
| F-9 | a wake fact over 30 000 deliveries gives one event under 1 MiB with `count` and 100 IDs; the next normal event arrives | `test-core`, `test-human` |
| F-10 | `tail --full` into a blocked pipe while mail goes on: the CLI's memory stays bounded, a gap follows, output resumes in order once the pipe drains; a closed pipe exits 0 | `test-client` |
| F-11 | an injected failure reading the event context: the send commits, is answered, and notifies; the subscriber is dropped with a gap | `test-human` |
| F-12 | a project and a role with spaces, backslashes and a lone `-` split into the right fields and decode back | `test-client` |

The suite split is measured once the tests exist. If the gate still passes 30 s, the plan asks the user before changing the
budget (POL-001).

### The faults of the brief (§8) that name the CLI, the human or the admin socket

| Case | Where |
|---|---|
| From a jail, neither `human.sock` nor `admin.sock` can be reached | by hand at audit, from a real jail (the done-when list) |
| The CLI refuses inside an agent session, also with `POSTAL_SOCKET` blank | `test-client`; by hand from an agent shell |
| Response lost after commit, then retry, for the human's `send` | `test-human`, through `tests/relay.ts` |
| Response lost, then the name is reused, then retry, for `send` (replays) and for `cap` (not resent) | `test-human` |
| Body contains newlines and terminal escapes: one safe line in `queues` and `tail` | `test-client`, and the e2e test |

### Documents that change

- `docs/install.md`: the `postal` command, its completion, `POSTAL_NOTIFY`, and going back past migration 5.
- `docs/development.md`: five broker suites with `:human` (`just test-human`), `test-client`'s `cli/` directory, and the checks
  outside the gate with when to run them (POL-001): the jail check and the agent-shell refusal by hand (the table above).
- `protocol/examples/`: §3's examples.
- At reconcile, through REVs: brief §4 (bare names across projects, ambiguity refused, prefixes), §5 (`thread`, `tail` filters,
  the notification, the full flag still escapes), §6 and DEC-031 (the cap's three sources). DEC-018 is already superseded by
  DEC-035.

### Code impact

| Path | Change |
|---|---|
| `broker/migrations/0005-human.sql` | new (§2) |
| `broker/core/protocol.lisp` | `read-request` with owner and role, roles in `*request-table*`, human and admin hellos, `human-unavailable` retired, human field forms, `queues`/`thread`/`tail`/`cap`, error codes, the event line |
| `broker/core/mail.lisp` | `human-unavailable` refusal removed, caller as an address, `counted-p`, `wakes-p`, name and prefix resolution in the rules, new inbox fields |
| `broker/core/decide.lisp` | `decide-human`, `cap-received` and `decide-cap`, `stored-launch` project and override, notify effects |
| `broker/core/events.lisp` | new: `fact-events` |
| `broker/core/notification.lisp` | new: `notification`, `notification-text` |
| `broker/core/views.lisp` | new: `thread-answer`, `queues-answer`, the history events |
| `broker/broker.lisp` | `commit-change`, `change-as-human`, `read-under-lock`, publishing, subscribers, owner dispatch, the human and admin hellos in `serve-line`, the `notifier` slot and `carry-out`'s `:notify` clause |
| `broker/socket-server.lisp` | owners, the two listeners, a `role` slot on the connection, the subscriber bound and overflow |
| `broker/store.lisp` | address insert on registration, `requests.address`, `read-standing` of `human`, `read-inbox`'s confinement of `human`, `read-name-holders`, prefix reads, `read-thread`, `read-queues`, history, `read-projects`, `:cap-set` |
| `broker/notifier.lisp` | new |
| `broker/main.lisp` | `POSTAL_NOTIFY`; `run-broker` makes the notifier and sets the broker's slot (`stop-broker` joins it, §6) |
| `broker/postal-broker.asd`, `broker/t/` | the new modules and the `test-human` suite; `store-test.lisp`'s `*migration-numbers*`; the `human-unavailable` assertions in `t/core/protocol-test.lisp`, `t/core/mail-test.lisp`, `t/core/decide-test.lisp` and `t/mail-test.lisp` (§3) |
| `client/connection.ts`, `client/protocol.ts` | `connectClient`, `retransmit: false`, events, new requests |
| `cli/` | new: `postal.ts`, `commands.ts`, `format.ts` and their tests |
| `shell/_postal` | new |
| `flake.nix`, `tsconfig.json`, `justfile`, `biome.json` | packaging, the new suite, globs |
| `tests/` | e2e tests; `TestHost` gains the human socket and a recording notifier; `mcp.test.ts`'s mail to `human` is accepted, and its status result gains `message` |
| `docs/install.md`, `docs/development.md`, `protocol/examples/` | as above; `error-human-unavailable.json` removed; `result-of-status.json` gains `message` |

### Assumptions and what is left open

- **ASM-001**, held: the escaping rules and lengths are first values, each in one pure function.
- **A human shell has no `POSTAL_SOCKET`**, also in a zmx session, because only the launcher sets it for its harness (scope).
- **`tail` may become its own chore** if the plan shows it is more than a session's work (the user, 2026-12-22). §5 is written so
  that it can: nothing else depends on subscribers.
- Whether zsh completion needs an `fpath` line in `~/flakes` (Packaging).

