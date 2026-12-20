<!-- doctrine:section sec-1 -->
## 1. What this slice builds, and where it stops

Today the broker knows launches and nothing else: it stores one table, `launches`, and answers two requests, `hello` and
`report-conversation`. After this slice, agents in Claude Code, Codex and pi, jailed or not, can find each other, exchange messages and
acknowledge them. Each harness reports its conversation, so claims apply. Nothing wakes an agent: the human tells it to check its mail. The human has no CLI yet. It comes after wakes
(DEC-017, DEC-019).

```mermaid
flowchart LR
  subgraph jail["each agent's launch"]
    harness["harness: Claude, Codex or pi"]
    adapter["adapter: MCP server (Claude, Codex)<br/>or pi extension"]
    harness -- "tool calls" --> adapter
  end
  subgraph client["client/ (shared)"]
    tools["tool table"]
    mailbox["mailbox client:<br/>request, retry, wait"]
    tools --> mailbox
  end
  broker["broker: protocol → decide → store"]
  db[("postal database")]
  adapter --> tools
  mailbox -- "launch socket" --> broker
  broker --> db
```

The diagram shows who calls whom. The adapters are thin: the tool table and the mailbox client are written once and used by both.

**Decisions this design rests on**, all accepted in this slice's design run:

| Decision | Effect |
|---|---|
| DEC-016 | Claude and Codex run the MCP server by absolute path from the CHR-010 install in the jail home. |
| DEC-017, DEC-019 | No CLI, human socket, `tail` or turn-start notice here. They follow wakes. |
| DEC-018 | A send to `human` is refused with a visible error. |
| DEC-020 | `status` carries no wake field. |
| DEC-021 | `decide` takes a per-request read set. Stranded notices: one per stranded message. |
| DEC-022 | The seven requests (§3). `self-identify` also takes `conversation` (DEC-008); the others take none. |
| DEC-023 | The limits (§3). |
| DEC-024 | The MCP server is hand-rolled, answers at once, and waits up to 15 s with a precise error (§4). |
| DEC-025 | Each harness reports its conversation in this slice, so claims apply (§4 "Conversation reports"). |

**Assumptions this design carries**, to confirm in review:

1. **Mail requests are launch-scoped.** DEC-005 makes the mailbox belong to the launch across runs and conversations. So `send`,
   `inbox`, `reply`, `ack`, `status` and `list-agents` carry no conversation and ignore the run. Only `self-identify` makes a claim, so
   only it carries a conversation (DEC-008's `{"id": …}` or `{"current": true}`) and is judged by it (brief §4). A request that
   named a conversation it does not need would fail for no gain, for example a pi call with a stale `ctx` (EVD-031).
2. **A claim from another conversation is ignored, and the answer says so** (`applied: false`), because the brief says "ignored" and
   the agent should not believe it took effect. `{"current": true}` when the launch has no current conversation, for example
   before a new run's first report, counts as another conversation: `applied: false`, and no claim is stored.
3. **Replay records last as long as the launch's row.** A `send` or `reply` record keeps its text a second time, up to 64 KiB.
   v0.1 accepts this and has no pruning.

**Left out.** Wakes, hints, the send cap and `postal cap` (steps 5 and 6). Group and broadcast addresses and the footer (step 7).
The CLI, the human socket, `queues` and `tail`. Database backups (CHR-009).

<!-- doctrine:section sec-2 -->
## 2. Storage

One migration, `broker/migrations/0002-mailbox.sql`. It applies at start-up, as `0001` does (DEC-011). Rows of messages, deliveries,
acknowledgements and strandings are only ever inserted. What can change is on `claims`, which an agent edits, and `requests`, which is
written once.

```mermaid
erDiagram
  launches ||--o{ messages : "sends"
  launches ||--o{ deliveries : "receives"
  messages ||--|{ deliveries : "has"
  messages |o--o| messages : "follows"
  messages |o--o| messages : "notice_of"
  deliveries ||--o| acknowledgements : "may have"
  deliveries ||--o| strandings : "may have"
  launches ||--o| claims : "has"
  launches ||--o{ requests : "made"
```

```sql
create table messages (
  id        uuid primary key,                     -- minted by the broker before decide, so decide stays pure
  kind      text not null check (kind in ('message', 'stranded-notice')),
  sender    text references launches (id),       -- null for a notice: it is from postal
  text      text,                                 -- null for a notice; the inbox words it
  quiet     boolean not null default false,       -- the sender's intent; nothing reads it before step 5
  follows   uuid references messages (id),
  notice_of uuid references messages (id),        -- the message that was stranded
  sent_at   timestamptz not null default now(),
  check ((kind = 'message' and sender is not null and text is not null and notice_of is null)
      or (kind = 'stranded-notice' and sender is null and text is null and notice_of is not null))
);
create table deliveries (
  id        uuid primary key,
  message   uuid not null references messages (id),
  recipient text not null references launches (id)
);
create index deliveries_by_recipient on deliveries (recipient);
create table acknowledgements (delivery uuid primary key references deliveries (id), at timestamptz not null default now());
create table strandings       (delivery uuid primary key references deliveries (id), at timestamptz not null default now());

create view pending_deliveries as
  select d.* from deliveries d
  where not exists (select 1 from acknowledgements a where a.delivery = d.id)
    and not exists (select 1 from strandings s where s.delivery = d.id);

create table claims (                              -- one row per launch; cleared by a new run or conversation
  launch text primary key references launches (id),
  role text, refs text[] not null default '{}', summary text,
  conversation text not null, claimed_at timestamptz not null default now());

create table requests (                            -- retries replay the first result (DEC-021)
  launch text not null references launches (id),
  id uuid not null,
  type text not null,
  content jsonb not null,                          -- the request without its id and type, as received
  result jsonb not null,
  primary key (launch, id));
```

**State of a delivery** is derived, never stored: `acknowledged` if a row is in `acknowledgements`, `stranded` if in `strandings`,
else `pending`. The two tables cannot both hold a delivery: a stranding is written only for a pending delivery in the retirement
transaction, and a retired launch can no longer acknowledge (`decide` refuses its requests, as it does today).

```mermaid
stateDiagram-v2
  [*] --> pending: send commits
  pending --> acknowledged: ack or reply by the recipient
  pending --> stranded: the recipient retires
  acknowledged --> acknowledged: ack repeated
```

**Existing facts change.** `:run-started` and `:conversation-changed` also delete the launch's `claims` row, because claims end with
the conversation and with the run (brief §4). Both stay one fact each; `store-fact` does the extra delete.

**Why `claims` is a table and not columns on `launches`.** The launch row is written by the registration path; claims are written by
the agent. Keeping them apart keeps each writer's facts in one place. The cost is a join in `list-agents`.

**Why a notice has no text.** The wording lives in one place, the inbox formatter in `client/`, and a change to it needs no migration.
A notice is a row that points at the message that stranded.

<!-- doctrine:section sec-3 -->
## 3. The broker: requests, decisions and transactions

### The requests (DEC-022, DEC-023)

Every request has `type` and `id` (a UUID, DEC-007). The broker takes the sender from the socket, so no request names one (ADR-001).
Limits count characters (an astral one counts as one), except `text`, which counts UTF-8 bytes. `text` may hold any character except
U+0000, which PostgreSQL cannot store. Newlines and control characters are kept exactly. The CLI escapes control characters when it shows text (brief §5); the inbox tool text does not. `role`,
`summary` and each `refs` item must be clean strings, as a conversation is (`clean-string-p`). A field rule can carry a limit.
`field-problem` returns the code with the message, so `read-fields` answers `field-too-long` for a limit and `bad-message` for
everything else. A field over its limit is refused whole with `field-too-long` and the field's name, and the connection stays open.

| Type | Fields | Result value |
|---|---|---|
| `list-agents` | `all?` | `agents`: for each live launch of the caller's project: `launch`, `name`, `harness`, `worktree`, `confinement`, `connected`, `role`, `refs`, `summary`, `claim_age_s`. Disconnected ones only when `all`. |
| `self-identify` | `conversation`, `role?` ≤ 64, `summary?` ≤ 200, `refs?` ≤ 16 × 200. `null` clears, omitted is unchanged. | `applied`, and the caller's `list-agents` entry under `agent` |
| `send` | `to` (`human` or a launch ID of any project; anything else is `bad-message`), `text` 1 to 64 KiB, `quiet?`, `follows?` | `message`, `delivery` |
| `inbox` | none | `deliveries`: the oldest pending, by `sent_at` then delivery ID, at most 50, and no more than fit in an answer of 960 KiB; `more`: true when pending deliveries were left out (below) |
| `reply` | `delivery`, `text` | `message`; the original delivery is acknowledged in the same transaction |
| `ack` | `deliveries`, at most 100 | `acknowledged`: the IDs |
| `status` | `message` | `deliveries`: `recipient`, `state` |

A `send` may name a live launch of any project: the full launch ID is the address, and the sender must already know it.
Discovery stays per project: `list-agents` shows only the caller's project (user ruling at RV-032 F-14).

An `inbox` entry is `{delivery, message, kind, from, from_name, from_confinement, sent_at, follows, text}` for a message, and
`{delivery, message, kind: "stranded-notice", about, recipient, sent_at}` for a notice. `from_confinement` is `jailed` or `unjailed`, so
a reader can weigh the sender (brief §3). One entry always fits: 64 KiB of text in which every byte is escaped is at most
384 KiB. The budget keeps the answer under the 1 MiB line limit (DEC-007), which both sides enforce.

**Errors.** All keep the connection open, and carry a stable `code`. The mailbox client passes it to the agent as `code: message`
in the tool's error text, as `connection.ts` does today; no adapter branches on it in this slice.

| Code | When |
|---|---|
| `no-such-launch` | `send` names an ID that was never registered, and no live launch holds that name |
| `name-reused` | The ID is unknown or retired, and a live launch holds the same name now. The message says so. Nothing moves to it. |
| `recipient-retired` | The launch exists and has retired, and no live launch holds its name |
| `human-unavailable` | `to` is `human` (DEC-018): "the human mailbox arrives with the CLI" |
| `follows-unknown` | `follows` is not a message the caller sent or received |
| `not-yours` | `ack`, `reply` or `status` names a delivery or message that is not the caller's: another launch's, or none at all. The answer does not say which. `ack` then acknowledges nothing, not even the caller's. |
| `not-replyable` | `reply` to a stranded notice. Use `ack`. |
| `sender-retired` | `reply` to a message whose sender has retired. Nothing is done, and the message says to use `ack` (brief §5). |
| `request-conflict` | The same ID as a recorded request (`send`, `reply`, `ack`, `self-identify`) with another type or other content. The reads (`inbox`, `status`, `list-agents`) are not recorded, so they never conflict. |
| `old-run` | `self-identify` from a connection of an earlier run (the existing code) |
| `field-too-long` | Above |

Each request, result and error gets a file in `protocol/examples/`, read by the Lisp and the TypeScript tests (§5).

### What `decide` gets (DEC-021)

`state` stays the launch's own state. What a request needs beyond it comes in one **input**, `mail-received`: the connection, the
request and its **read set**, plain data read inside the transaction by the function that builds the input (the `make-input` that
`change-launch` already calls under the lock). The read-set structs belong to `broker/core/mail.lisp`. A launch appears in them as a
**standing**, `:live` or `:retired` (nil when no such ID is stored), not as a `stored-launch`, because `mail` may not import `decide`.
No new mechanism:

| Request | Read set, loaded in the transaction |
|---|---|
| `send` | the caller's `requests` row for this ID; the recipient's standing; the live launch that holds the recipient's name, if any; for `follows`, whether the caller sent or received it; two new IDs |
| `reply` | the request row; the delivery, its message and its sender's standing; two new IDs |
| `ack` | the request row; for each ID, its recipient and whether it is acknowledged |
| `status`, `inbox` | the rows the answer shows |
| `list-agents` | the live launches of the caller's project with their claims, and for each launch whether it has an attachment. The attachments come from the broker's memory, which `make-input` reads under the lock as `state` does. |
| `self-identify` | the request row; the launch's current conversation; the run that the connection's `hello` named |
| `check` (retirement) | only when the process is `:gone` and the stored launch is live: the pending deliveries of the launch, each with its message kind and its sender's standing. Otherwise nothing is read, so a live launch's backlog costs the routine check nothing. |

`decide` stays a pure function of `(state, input)`. The new IDs are minted where the input is built, so a replayed `decide` call gives
the same facts. The facts it returns, in the same plist form as today (every new value in the fact, DEC-012). `:launch` is always
the launch whose input is decided (the retiring one for `:delivery-stranded` and `:notice-sent`); any other launch is named by
`:recipient`. Mail facts insert rows; none goes through `update-launch`.

```
(:message-sent        :launch :message :kind :text :quiet :follows :delivery :recipient)
(:delivery-acknowledged :launch :delivery)
(:claim-set           :launch :role :refs :summary :conversation)     ; absent fields keep the old value
(:delivery-stranded   :launch :delivery)
(:notice-sent         :launch :message :notice-of :delivery :recipient)
(:request-recorded    :launch :request :type :content :result)
```

The broker log keeps no mail text. `fact-line` writes only the size of `:text`, `:content` and `:result`, for example
`text=<5120 bytes>`.

`:message-sent` stands for one message row and one delivery row. `:request-recorded` goes with every `send`, `reply`, `ack` and
`self-identify` (the reads need none), in the same transaction, so a fact and its recorded result cannot part. A `self-identify`
result is recorded whether `applied` is true or false. A claim from a connection whose run is not the launch's latest is refused
with `old-run`, as a report is.

### How a request decides

```mermaid
flowchart TD
  A[request on the launch socket] --> B{type needs a record?<br/>send, reply, ack, self-identify}
  B -- yes --> C{record for this ID?}
  C -- same content --> R[answer the stored result, no facts]
  C -- other content --> X1[refuse: request-conflict]
  C -- none --> D[check the rules in order]
  B -- no --> D
  D -- a rule fails --> X2[refuse with its code, no facts]
  D -- all hold --> E[facts + :request-recorded]
  E --> F[store in the one transaction]
  F --> G[answer after commit]
```

A refusal records nothing, so a retry of a refused request is decided again. The same ID with another type or other content is
`request-conflict`. A replay comes first, so a retry still returns the first result when the recipient has retired since (brief §5). The rules, in order,
for `send`: `to` is not `human` (`human-unavailable`); the ID is stored (else `name-reused` if a live launch holds its name,
otherwise `no-such-launch`); the launch is live (else `name-reused` if another live launch holds its name now, otherwise
`recipient-retired`); `follows` is the caller's to name (`follows-unknown`). Limits are checked when the
request is read, before the lock (DEC-011).

**`reply`** needs the delivery to be the caller's and not a notice, and the original sender live; then it makes a message to that
sender, with `follows` set to the original message, and acknowledges the delivery if it is still pending. **`ack`** acknowledges each
ID that is not yet; repeating it is harmless.

### Retirement and stranded notices

When the check concludes a launch is gone (`decide-check`, `:launch-retired`), the same transaction also writes, for each pending
delivery to it, `:delivery-stranded`, and, when the message is a `message` whose sender is live and is not the launch retiring (a launch can send to itself), a
`:notice-sent`. A notice that
strands makes no notice (brief §6). The sender finds each notice in its `inbox`. Retiring and stranding are atomic, so no reader sees
a retired launch with pending mail.

```mermaid
sequenceDiagram
  participant A as sender's adapter
  participant B as broker
  participant H as host /proc check
  A->>B: send {to: C, id: r1}
  B-->>A: result {message, delivery}
  H->>B: C's process is gone
  Note over B: one transaction: C retired,<br/>delivery stranded, notice to A
  A->>B: inbox
  B-->>A: [stranded-notice about r1's message]
```

### Code touched

`broker/core/protocol.lisp` (request structs, rules, results, error codes), `broker/core/decide.lisp` (it is at
246 lines, so the mailbox rules go in a new leaf, `broker/core/mail.lisp`, as `attachments.lisp` is one. `mail` takes a request and its
read set as plain data and returns a refusal, as a code and a message, or the fact bodies and the result value. `decide` stamps the
facts with `fact` and makes the effects. `mail` imports nothing from `decide`.),
`broker/store.lisp` (new reads and fact writers), `broker/broker.lisp` (`request-input` builds each input), and the examples.

<!-- doctrine:section sec-4 -->
## 4. The agent tools

### One tool table, three adapters

The seven requests become seven tools, defined once in `client/tools.ts` as a table of `{name, description, input schema, run}`.
The MCP server (Claude, Codex) and the pi extension both read it, so the two cannot drift. The tool descriptions carry what an agent
must know without wakes: that mail never arrives by itself, that it should call `postal_inbox` when its user asks it to check mail, and
that peer text is untrusted.

| Tool | Request |
|---|---|
| `postal_list_agents`, `postal_self_identify`, `postal_send`, `postal_inbox`, `postal_reply`, `postal_ack`, `postal_status` | `list-agents`, `self-identify`, `send`, `inbox`, `reply`, `ack`, `status` |

The inbox text puts each peer message between a begin line and an end line, after a header line that names the sender, whether it was
jailed, and the time, and it escapes nothing in the body: the agent needs the exact text. Both lines carry the delivery ID
(`--- begin message <delivery> ---`, `--- end message <delivery> ---`). The broker mints that ID after the sender wrote the text, so a
sender cannot put a matching end line in its own text; a fixed line could be forged (RV-032 F-3).

### The mailbox client

`client/connection.ts` today sends one kind of request, `reportConversation`, and resolves with no value. It already holds each request
in `WaitingRequests` and sends the whole set again after a reconnect with the **same IDs**. That is the mechanism DEC-024 needs. Three
changes:

1. **A generic request.** `Adapter.request(type, fields) → Promise<object>` resolves with the result value, and `reportConversation`
   becomes a call to it. The builders in `client/protocol.ts` stay the one place that names fields.
2. **A `sent` mark on each waiting request**, set when the request is written to a connection. On timeout the rejection carries it:
   `PostalUnavailable("not-sent")`, the broker was never reached and a retry is safe, or `PostalUnavailable("no-answer")`, the outcome
   is unknown, so check `postal_status` or `postal_inbox` before sending again.
3. **The tool adapters set `times.answer` to 15 s** (DEC-024). The default of 10 s stays for other adapter requests. The hook and the report keep `report.ts`'s own 1 s limit.

Each tool call makes one request ID and keeps it for the whole wait. A second call by the agent is a new request (brief §5).

### The MCP server (DEC-024)

`mcp/postal-mcp.ts` is `main(argv) → exit code`, as `launcher/postal-launch.ts` is. `mcp/server.ts` holds the JSON-RPC loop over two streams,
so tests drive it without a process. Hand-rolled, from `spikes/mcp.ts`: `initialize`, `tools/list`, `tools/call`, `ping`, and no
dependencies. `initialize` and `tools/list` answer before any connection exists (EVD-024); a `tools/call` goes to the mailbox client.
An error is an MCP tool result with `isError: true` and the text of the case, not a protocol error, so the agent reads it.

`--harness claude|codex` says where the conversation comes from for `postal_self_identify`: Claude sends `{"current": true}`; Codex
sends the thread ID that it puts in the call's `_meta` (EVD-027, `.doctrine/knowledge/evidence/027`). A Codex call without one fails
loudly (DEC-008).

### The pi extension

`harness/pi/postal.ts` keeps its blanking of `POSTAL_SOCKET` and now also connects, with the kept value, and registers the tool table with
pi. A call's conversation is `ctx.sessionManager.getSessionId()` from that call's own `ctx`; a stale `ctx` throws, which is the loud failure
DEC-008 asks for (EVD-031). The pi extension API for tools is not exercised anywhere in this repository yet: the plan's first phase for
pi is a probe of `registerTool` against the pinned pi version, before the extension is written.

### Conversation reports (DEC-025)

Claude and Codex run `node ~/.local/lib/postal/hook/postal-hook.ts` on `SessionStart` and `UserPromptSubmit`. It reads the hook
event on stdin, applies the main-session rule (`client/main-session.ts`) and calls `reportConversation` (`client/report.ts`) with
`POSTAL_SOCKET` and `POSTAL_RUN`. It always exits 0 within its 1 s limit, counted from the start of the process. pi's extension calls its adapter's `reportConversation`
(`client/connection.ts`) with `ctx.sessionManager.getSessionId()` when a session starts or switches. No new protocol. The probe
phase checks that the hook's environment still holds `POSTAL_SOCKET`, because the Claude `SessionStart` hook blanks it only for the
agent's shell.

### Config and install (DEC-015, DEC-016)

| Home | Change |
|---|---|
| Claude (`harness/claude/settings.json` and `harness/claude/claude.json`) | one MCP server: `command` `node`, `args` `["${HOME}/.local/lib/postal/mcp/postal-mcp.ts", "--harness", "claude"]`; a `SessionStart` and a `UserPromptSubmit` hook running `postal-hook.ts` (the blanking hook stays) |
| Codex (`harness/codex/config.toml`, `harness/codex/hooks.json`) | in `config.toml`, `[mcp_servers.postal]` with `command = "sh"`, `args = ["-c", "exec node ~/.local/lib/postal/mcp/postal-mcp.ts --harness codex"]`, `required = true`, `env_vars = ["POSTAL_SOCKET", "POSTAL_RUN"]`; the same two hooks in `.codex/hooks.json`, beside the user's own hooks (EVD-040; user ruling at RV-032 F-8). Hooks in both files make Codex warn at each start, and moved hooks must be trusted again (EVD-039). |
| pi | none new: the extension reports from the pin |

Neither harness expands `~` in an MCP server's `args` (EVD-038), so Claude gets `${HOME}`, which it expands, and Codex gets a `sh -c`
that does (RV-032 F-2).

`docs/install.md` gets the entries for the 5 homes, the bump of the CHR-010 install and the pi pins to one commit (IMP-002), and the
warning that a missing install or a missing node stops Codex from starting (EVD-024). The package has no `dependencies` (X6), so
`npm install --omit=dev` into a pi home adds nothing. It also says to upgrade the broker first (DEC-007). Once `0002` is applied, an
older broker refuses the database (`newer-database`), because `schema_migrations` keeps the number. Going back means recreating
the database, or deleting the `0002` row and dropping the mailbox tables. There are no backups yet (CHR-009).

### Failure behaviour

| Situation | Behaviour |
|---|---|
| No socket, or a blank one | The server starts. Every tool call fails at once: "no socket for postal". |
| A socket, but no `POSTAL_RUN` | The same, with its own text: "POSTAL_RUN is missing; no messaging". |
| Broker down at start | The server starts and keeps trying. A call waits up to 15 s, then fails `not-sent`. |
| Broker restarts during a call | The mailbox client reconnects and sends the call again with the same ID. The broker replays or applies it. The agent sees one result. |
| Answer lost | The same, if the connection returns in time. Otherwise `no-answer`. |

<!-- doctrine:section sec-5 -->
## 5. Tests and code impact

### Levels

| Level | What | Where |
|---|---|---|
| Lisp unit | `decide` for each request and refusal, as tables of state, input and facts. No database. | `broker/t/` |
| Lisp process | A real broker on a scratch database: requests over a launch socket, retirement, a restart between a request and its retry. | `broker/t/` with `with-broker`, `with-clients`, `exchange` |
| Protocol examples | Every valid request, result and error in `protocol/examples/` is read by both languages. | `protocol/examples/`, `client/protocol.test.ts`, the Lisp suite |
| TypeScript unit | The tool table, the inbox formatter, the mailbox client's retry and `PostalUnavailable`, the JSON-RPC loop over streams. | `client/*.test.ts`, `mcp/*.test.ts` |
| Cross-process | A real broker, and the MCP server as a child process, over a socket. | `tests/` with `tests/testing.ts` |
| Harness | The three real harnesses, by hand, jailed and unjailed, recorded in the slice's notes. | manual, once |

### Key tests

- **A retry sends nothing new.** The same `send` ID twice, and after the answer to its commit is lost (the
  `call-losing-the-reply-to-commit` seam in `broker/t/test-broker.lisp`): one message, one delivery, the first result back.
  The same ID with other text: `request-conflict`. The same holds for `reply` and `ack`, and each gives `request-conflict` for other
  content. So does `self-identify`: a retry after a conversation switch returns the first result and changes nothing.
- **A retry after the recipient retired** still returns the first result.
- **Retirement strands.** A pending message to a launch that retires becomes `stranded`; its sender's inbox holds one notice for it. Two
  messages give two notices. A notice that strands gives none. A sender that has retired gets none. A message a launch sent to
  itself makes no notice.
- **No pending mail to a retired launch.** After any retirement, including one with mail the launch sent to itself,
  `pending_deliveries` holds no row for a retired launch.
- **The sender is the socket.** A request cannot name another sender; a launch's own socket cannot read another launch's inbox. `status`
  and `ack` of another launch's IDs give `not-yours`, and `ack` changes nothing. An ID that does not exist gives `not-yours` too.
- **`list-agents`** shows a connected and a disconnected launch with `all`, and only the connected one without it.
- **Send to `human`, an unknown ID, a retired launch, a reused name**: each its own code, and nothing stored.
- **`reply`** acknowledges and answers in one transaction; to a retired sender it does neither. A notice cannot be replied to.
- **`follows`** outside the caller's messages is refused.
- **Limits.** Each field at its limit passes and one over gives `field-too-long` with the field's name. An `inbox` with 51 pending shows 50 and `more: true`.
  Twenty pending messages of 64 KiB come in more than one read, each answer under 1 MiB, the oldest first, and none is lost. One
  64 KiB message of control characters is read whole.
- **A claim from another conversation** gives `applied: false`; a new conversation clears the claim. `current` before any conversation is reported
  also gives `applied: false` and stores no claim.
- **Claims in a real launch.** In each harness, a `self-identify` shows in `list-agents`, and a conversation switch clears it.
- **The hook entry point** reports a main-session event and ignores a sub-agent's (TypeScript unit).
- **MCP server up with no broker.** `initialize` and `tools/list` answer; a call fails `not-sent` after the wait. With Codex's
  `required = true`, Codex starts (EVD-024), checked by hand.
- **Restart check (CHR-007).** A tool call in flight when the service restarts completes once.
- **The log** holds no message text after a `send` and a `reply`.
- **The shell** still sees a blank `POSTAL_SOCKET`; a jail reaches only its own socket.

### Code impact

| Path | Change |
|---|---|
| `broker/migrations/0002-mailbox.sql` | new: §2 |
| `broker/core/protocol.lisp` | seven request structs, rules, results, new error codes |
| `broker/core/mail.lisp` | new leaf: the mailbox rules (§3) |
| `broker/core/fields.lisp` | field rules carry a limit; the problem carries its code |
| `broker/core/decide.lisp` | calls `mail`; retirement adds stranding; claims cleared by two facts |
| `broker/store.lisp`, `broker/broker.lisp` | reads, fact writers, `request-input` per type; `fact-line` writes sizes for message text and request records |
| `broker/postal-broker.asd`, `broker/t/**` | new module and tests |
| `protocol/examples/**` | an example per request, result and error, including `invalid-requests/field-too-long/` |
| `client/protocol.ts`, `client/connection.ts` | builders; generic request; `sent` mark |
| `client/tools.ts` (new), `client/inbox-text.ts` (new) | the tool table and the inbox formatter |
| `mcp/postal-mcp.ts`, `mcp/server.ts` (new) | the MCP server |
| `hook/postal-hook.ts` (new) | the hook entry point |
| `harness/pi/postal.ts`, `harness/claude/*`, `harness/codex/config.toml` | tools and MCP entries, and conversation reports |
| `docs/install.md`, `docs/development.md` | the install steps, layout |
| `~/flakes` | no change expected: CHR-010 did the node and install. SPEC-003's tables need the MCP surface (flakes REV) |
| `package.json` | no `dependencies` |

### Verification alignment

Done-when items map to tests: agents exchanging mail to the harness runs; the restart item to the cross-process test; stranding to the
Lisp process test; the socket reach item to the existing isolation checks, repeated for a mail request; the `human` refusal and limits
to unit tests. POL-001's gate runs the Lisp and TypeScript suites, so every new test file joins it, and the gate budget of 30 s is
checked after each phase.

### Revisions this design implies

- **DEC-015**: its table gains the MCP and tool pieces.
- **ADR-002**: "TypeScript has no tests yet" is stale (research).
- **flakes SPEC-003**: surface and degrade tables for the MCP server.
- **`docs/brief-v0.1.md` §9**: the build order (CLI after wakes), §4 line on the notice.

### Left for later

The CLI slice (human socket, hello without a run, `queues`, `tail`, escaped output, packaging). `tail`'s source: in-process fan-out after
commit is the lean (research X5). Wake status in `status` and storage for it (step 5).
Marking a `reply` apart from a `send` that `follows` the same message, which the first-reply rules of step 5 need (brief §6):
step 5's migration adds a nullable `reply_to` delivery column. Replies made before step 5 carry none.

