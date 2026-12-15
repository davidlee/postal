<!-- doctrine:section sec-1 -->
## 1. What this slice builds, and where it stops

Postal needs to know which agent sessions exist, which of them it can reach now, and which conversation each one is showing. This slice
builds that: a broker that keeps the list, and a TypeScript library that adapters will use to connect to it. No messages are sent yet.

**Terms.** A *launch* is one zmx session instance, and its ID is `NAME@PID-CREATED`. An *attachment* is one adapter's connection to the
broker. A *run* is one start of a harness inside a launch: a launch that holds a shell can have several, one after another.

```mermaid
flowchart LR
  subgraph host
    launcher["launcher<br/>(stub here, IMP-001 later)"]
    reg[("registrations/<br/>ID.json")]
    dir[("launches/ID/<br/>postal.sock")]
    zmx["zmx list"]
    broker["broker<br/>(Common Lisp)"]
    db[(PostgreSQL)]
  end
  subgraph jail["jail, or plain host process"]
    client["client library<br/>(TypeScript)"]
    harness["harness<br/>(stub here)"]
  end
  launcher -- "1 creates" --> dir
  launcher -- "2 writes" --> reg
  launcher -- "3 becomes" --> jail
  broker -- "reads" --> reg
  broker -- "polls" --> zmx
  broker -- "opens the socket" --> dir
  broker --> db
  client -- "connects" --> dir
  harness -- uses --> client
```

The diagram shows who touches what. The launcher and the broker never talk to each other directly: the launcher leaves a file, and the
broker finds it, at once or after a later start. A jail sees its own `launches/ID/` directory and none of the rest.

| Part | Responsibility |
|---|---|
| Broker, `broker/` | Finds launches, opens their sockets, notices when they have gone, tracks attachments and the current conversation, and stores what must survive a restart |
| Client library, `client/` | Connects in the background and reconnects; sends requests and matches replies; decides whether a hook event belongs to the main session |
| Protocol examples, shared | Messages that both sides must accept or reject alike |
| Stub launcher, stub harness, fake zmx | Drive the checks. They are test code. |

**Not in this slice:** messages, the human socket, the CLI and agent tools (step 4); wakes, turns, the send cap and the admin socket (step 5); real
adapters (steps 4 and 6); real launchers (IMP-001); running the broker as a user service, and its production database role (CHR-005). The
protocol leaves room for them.

**Governing records.** ADR-001: one socket per launch, only the broker writes to the database, and no transaction waits on a client.
ADR-002: Lisp broker, TypeScript clients, and tests that they agree. POL-001: `just gate` within 30 s. DEC-001 (address by launch) and DEC-003 to
DEC-012 are cited where they apply.

<!-- doctrine:section sec-2 -->
## 2. How a launch begins and ends

### Files

```
$XDG_RUNTIME_DIR/postal/          0700   POSTAL_RUNTIME_DIR replaces this path, for tests and development
├── broker.lock                          held by the running broker
├── registrations/<launch-id>.json       written by the launcher; never visible in a jail
└── launches/<launch-id>/         0700   created by the launcher; the only part mounted in the jail, read-only
    └── postal.sock               0600   created by the broker
```

- There is no fallback to `/tmp` (DEC-009).
- The broker and the launcher find the directory by the same rule, and whichever comes first creates it. Both set the modes shown
  explicitly, whatever the umask.
- **One broker for each directory.** A second one cannot take `broker.lock`, and exits with an error. Otherwise a development broker would
  replace the sockets of the real one.
- **Stopping the broker removes nothing.** The jails have these directories mounted, and a directory that is deleted and created again is
  not the one they see. A systemd unit must therefore not manage this path with `RuntimeDirectory=`.

### Registration file

```json
{
  "version": 1,
  "run": "5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5e",
  "zmx_dir": "/run/user/1000/zmx",
  "project": "postal",
  "worktree": "/home/david/dev/postal",
  "harness": "claude",
  "confinement": "jailed"
}
```

| Field | Meaning |
|---|---|
| `run` | A random ID, new each time a harness starts |
| `zmx_dir` | The directory of zmx sockets that the launch belongs to. The broker asks that one whether the launch still exists. |
| `worktree` | The root of the git worktree that the harness starts in, as an absolute path on the host. Outside a repository, the start directory. Groups depend on this field, and two worktrees can have the same directory name. |
| `project` | The directory name of the main repository, also for a linked worktree (RSK-002). Outside a repository, the start directory's name. |
| `harness` | A short lower-case name, such as `claude`. The broker accepts any, because it treats all harnesses alike. |
| `confinement` | `jailed` or `unjailed`, nothing else. Recipients rely on it. |

**Launch ID.** It comes from the file name, never from the content. Example: `postal.2@1707857-1797296380`. The launcher and the broker both
apply this rule:

- **Name:** letters, digits, `.`, `_` and `-`, not starting with `.`. zmx itself also accepts spaces and `@`.
- **Then** `@`, the pid, `-` and the creation time, both in digits.
- **Length:** the path of the launch's socket is at most 107 bytes, the limit on Linux.

A launch that breaks the rule gets no messaging.

**Reading the file.** The broker reads at most 16 KiB, from a regular file, and does not follow links. It silently skips names that start with
`.`, which are files still being written. It skips any other file that breaks a rule, and logs it once for each inode and modification time,
so a corrected file is read again (DEC-009).

**Versions.** The launchers and the broker are upgraded separately. The broker ignores fields that it does not know, because it has no way
to answer the launcher. New optional fields therefore keep the version. It skips and logs a file with a newer version.

### What a launcher must do

1. Go on only if it runs under zmx, `XDG_RUNTIME_DIR` is set and `POSTAL_SOCKET` is **unset**. Set but blank means that an agent started
   this harness (DEC-003, DEC-009).
2. Find its launch ID from `ZMX_SESSION` and `zmx list`, waiting at most 2 s: the command can hang. Check the ID against the rule above.
3. Create `launches/<launch-id>/` if it is missing. Never replace it: an earlier run's jail may still have it mounted.
4. Write the registration to a temporary file whose name starts with `.`, then rename it into place. Take the project and worktree from git,
   not from zmx's `project` label, which keeps its first value when the shell moves.
5. Mount only that directory in a jail, read-only, and set `POSTAL_SOCKET` to the socket's path as the harness will see it.
6. Start the harness in every case. If an earlier step failed or timed out, start it without `POSTAL_SOCKET`.

### States

```mermaid
stateDiagram-v2
  [*] --> Waiting: registration file found
  Waiting --> Live: zmx lists this exact instance
  Waiting --> [*]: gone, files deleted
  Live --> Live: new run, facts replaced and conversation cleared
  Live --> Retired: gone
  Retired --> [*]: files deleted, row kept
```

This shows what the broker believes about one launch. Only `Live` and `Retired` are stored. A launch that leaves `Live` never returns.

**Once a second** the broker reads the registration files, then runs `zmx list` for each `zmx_dir` in use. It reaches one of three
conclusions about each launch:

| What zmx says | Conclusion |
|---|---|
| The name, with the same pid and created | **Present** |
| The name, with another pid or created | **Gone** |
| The name is missing from two successful lists in a row | **Gone** |
| The name is missing from one list | Unknown, and counts as the first miss |
| The name without a pid: `status=unreachable` (hung) or `status=cleaning up` (just ended) | Unknown |
| The list failed, took over 5 s, or has neither a readable session line nor "no sessions found" | Unknown, for every launch in that directory |
| `zmx_dir` does not exist, so zmx is not asked | Unknown, for every launch in that directory |

Any answer except a miss sets the count of misses back to zero. The broker ignores single lines that it cannot read, because a newline in a
session's command splits its entry. If any line shows the exact instance, the launch is present.

**Unknown changes nothing.** Retirement cannot be undone: it deletes the directory that the jail has mounted, and from step 4 it strands
mail. So the broker needs good evidence. The last two rows matter because zmx 1.0.2 creates a missing directory and reports "no sessions
found" with success, and hangs if it cannot create it. After a reboot, launches stay `Live` until the first zmx session creates the
directory again, and are then retired.

### Events

- **Becomes live.** Store the launch and its facts, then open its socket. A stale socket file from an earlier broker is removed first. If the
  launch's directory is missing, log it and open nothing.
- **New run.** When `run` differs from the stored one, replace the stored run ID, `zmx_dir`, project, worktree, harness and confinement, and
  clear the current conversation (DEC-005). From step 4 that also clears the role, refs and summary. The same `run` changes nothing, so
  reading a file twice is safe. The broker also reads the file on **every** new connection, before it
  handles the first request. A hook can connect before the adapter, and the conversation that it reports must not be cleared afterwards.
- **Reading is part of the change.** The broker reads a registration file and applies it while it holds its lock (section 4). Otherwise one
  thread could apply an old version of the file after another had applied the new one. `zmx list` runs outside the lock, because it can wait.
- **Retires.** Mark it retired in one transaction. Then close its connections and socket, and delete the socket, the directory and, last,
  the registration file. The broker deletes only these names, and the directory only if it is empty. While the directory remains, so does the
  file, and the broker tries again each second, logging the problem once.
- **The file of a retired launch is found.** The launch stays retired. The broker finishes deleting its files, for example after it stopped
  halfway.
- **Broker starts.** In this order: take `broker.lock`; connect to the database and apply migrations; read the registration files, which
  applies new runs and finishes interrupted deletions; open the sockets of live launches; start the one-second check. It does not wait for
  zmx before it opens sockets.
- **The registration file disappears** while the launch is live: nothing changes. The stored facts are enough.

### Limits accepted

- A new launch waits up to about a second for its socket. The adapter retries (section 5).
- A launcher that stops between steps 3 and 4 leaves an empty directory until the next reboot.
- Two harnesses at once in one launch share its mailbox. The later registration sets the facts.
- Rows of retired launches are kept for good. From step 4, messages refer to them. At this scale they cost nothing.

<!-- doctrine:section sec-3 -->
## 3. The socket protocol

Each message is one JSON object on one line, in UTF-8 (DEC-007). The same format runs in both directions, so that the broker can send wakes
over it in step 5.

### Messages in this slice

```mermaid
sequenceDiagram
  participant H as hook
  participant A as adapter
  participant B as broker
  A->>B: hello (role adapter)
  B-->>A: result: launch ID
  H->>B: hello (role hook)
  B-->>H: result
  H->>B: report-conversation
  B-->>H: result
  H--xB: closes
  Note over A,B: the adapter stays connected
```

This shows the two kinds of connection: an adapter's lasts and counts as an attachment, and a hook's is short and does not.

```json
{"type":"hello","id":"0d5c…","version":1,"role":"adapter","instance":"77aa…","started":1797296391250,"wake":"conversation"}
{"type":"result","id":"0d5c…","value":{"launch":"postal.2@1707857-1797296380"}}
{"type":"report-conversation","id":"91be…","conversation":"0199c1f2-…"}
{"type":"error","id":"91be…","code":"bad-message","message":"unknown field: foo"}
```

| Field | Rule |
|---|---|
| `id` | A random UUID, new for each request. The answer repeats it. Sending a request again after a lost connection uses the same ID. From step 4 the broker stores it with `send`, `reply` and `ack`, so one ID both matches the answer and makes the retry safe. |
| `role` | `adapter` or `hook` |
| `instance`, `started` | Adapters only. A random UUID and the start time of the adapter's process, in milliseconds since 1970. Both stay the same across reconnects. |
| `wake` | Adapters only, optional. `any`: it can be woken. `conversation`: only with a known conversation ID, as in Codex (DEC-010). Left out: it cannot be woken. Step 5 uses it. |
| `conversation` | 1 to 200 characters, none of them control characters |

Nothing in a message names the sender. The broker knows the launch from the socket (ADR-001).

**Later requests** that depend on a conversation carry `"conversation":{"id":"…"}` or `"conversation":{"current":true}` (DEC-008). No message
in this slice needs it. `report-conversation` always has a real ID.

### Rules for the broker

| Input | Answer |
|---|---|
| The first message is not `hello`, or none arrives within 5 s | `hello-required`, then close |
| `version` is higher or lower than the broker supports | `unsupported-version`, then close |
| A line is longer than 1 MiB, counted while reading | `too-long`, then close |
| The line is not a JSON object in valid UTF-8 | `bad-json`, then close |
| Unknown type | `unknown-type` |
| A field is unknown, missing or has a wrong value, or any string holds U+0000, which PostgreSQL cannot store | `bad-message` |
| A bug or a failed query | `internal`. The details go to the log only. |

When the broker cannot read an `id`, the error has `"id":null`. Any condition raised while parsing counts as `bad-json`: the number `1e400`, for
example, raises an arithmetic error in jzon, not a parse error.

**Limits.** A launch can have 64 connections. One more gets `too-many-connections` and is closed. A client that does not take an answer within
5 s is closed. A client that stops halfway through a line may stay: it holds one thread, and no lock or transaction.

### Rules for the client

It ignores fields that it does not know. If a broker sends a request of a type that it does not know, it answers `unknown-type`. A newer broker
then learns at once that the request had no effect, instead of waiting for a timeout. Before sending, it replaces half surrogate pairs, which
Node accepts and jzon does not.

### Keeping both sides in agreement

`protocol/examples/` holds one file for each message, and both test suites read all of them. Each side is tested in the part that it plays:

| Examples | Broker test | Client test |
|---|---|---|
| Valid requests | It accepts them | It produces exactly these from the same values |
| Invalid requests, each with its error code | It answers with that code | |
| Valid answers | It produces exactly these from the same values | It accepts them |
| Invalid answers | | It rejects them |

Equality is of JSON values, not of text. The empty cells would need a validator that only tests use.

<!-- doctrine:section sec-4 -->
## 4. How the broker is built

### Modules

```mermaid
flowchart TD
  broker["broker<br/>lock, threads, start, stop"] --> store["store<br/>PostgreSQL"]
  broker --> files["runtime-files<br/>directory, registration files"]
  broker --> zmx["zmx<br/>runs zmx list"]
  broker --> server["socket-server<br/>listen, read lines, write lines"]
  store --> core
  files --> core
  zmx --> core
  server --> core
  broker --> core["core<br/>pure"]
```

An arrow means "depends on". The four modules in the middle do input and output, decide nothing, and do not know each other (DEC-012).

| Module | Owns |
|---|---|
| `core/launch-id` | The launch ID rule: parse, print, check |
| `core/registration` | Text of a registration file → registration, or the reason that it is bad |
| `core/zmx-listing` | Text from `zmx list` → sessions; sessions and a launch → `:present`, `:gone`, `:missing` or `:unknown` |
| `core/protocol` | Line → request or error; answer → line |
| `core/attachments` | The set of attachments: add, remove, is a launch connected, which adapter to prefer |
| `core/decide` | State and input → facts and effects |
| `store` | The connection, migrations, reading a launch, storing facts |
| `runtime-files` | `broker.lock`, reading registrations safely, deleting a launch's files |
| `zmx` | Running `zmx list` with a time limit |
| `socket-server` | One socket for each launch, the bounded line reader, write time limits |
| `broker` | The lock, the one-second check, carrying out effects, start and stop |

`core` is an ASDF system of its own, `postal-broker/core`, and depends only on jzon. Its tests run in a fresh Lisp process that loads nothing
else, so a use of PostgreSQL or sockets in the core fails the build. Each module is one Lisp package with an explicit export list.

### One path for every change

```
with the lock held:
  begin
    read the launch's row (and its registration file, where the input is a file or a new connection)
    (decide state input)  →  facts, effects
    store the facts
  commit
  update what is only in memory: attachments, count of misses
with the lock released:
  carry out the effects, in order
```

If anything fails before the commit, nothing is stored, memory is unchanged and no effect is carried out.

| Input | When | Facts | Effects |
|---|---|---|---|
| Registration read | Not stored, zmx lists the instance | `launch-registered` | open the socket |
| | Not stored, gone | | delete the files |
| | Live, other `run` | `run-started` | |
| | Retired | | delete the files |
| zmx evidence | Live, gone | `launch-retired` | close the connections and socket, delete the files |
| Hello | Live | `run-started`, if the file has another `run` | answer. An adapter is also attached. |
| | Retired meanwhile | | close |
| Conversation reported | It differs from the stored one | `conversation-changed` | answer |
| | It is the same | | answer |
| Connection closed | | | (detached, in memory) |

All other cases produce nothing. Each fact is also one line in the log, with the launch ID.

**Durable state is never cached.** The broker reads the row each time, so memory and database cannot disagree. Memory holds only what a
restart should lose: attachments, open sockets, counts of misses, and which bad files were already logged.

### Facts

| Fact | Carries, besides the launch ID |
|---|---|
| `launch-registered` | run, zmx directory, project, worktree, harness, confinement |
| `run-started` | the same fields |
| `conversation-changed` | conversation ID |
| `launch-retired` | the evidence: `replaced` or `missing` |

The v0.2 brief plans an event journal with named streams, appended in the same transaction as the rows. Two rules let these facts become its
events without a change to `decide`:

- **A fact is complete.** It carries every new value, so a reader needs neither the row nor the input that caused it.
- **A fact concerns one launch,** so it belongs in one stream.

Until then the rows are the only record, and a change overwrites the old value. The journal will not know what happened before it was added. The
log shows it, for as long as the log is kept.

### Tables

```sql
create table launches (
  id              text primary key,
  registered_at   timestamptz not null default now(),
  retired_at      timestamptz,
  run             uuid not null,
  zmx_dir         text not null,
  project         text not null,
  worktree        text not null,
  harness         text not null,
  confinement     text not null check (confinement in ('jailed', 'unjailed')),
  conversation    text,
  conversation_at timestamptz,
  check ((conversation is null) = (conversation_at is null))
);
create index launches_live on launches (id) where retired_at is null;
```

The name is part of the ID and is not stored again.

Migrations are files `broker/migrations/NNNN-name.sql`. Each runs in its own transaction, which also records its number in
`schema_migrations`. The broker refuses to start on a database with a newer migration than it has.

### Threads

| Thread | Number | Waits for |
|---|---|---|
| Check, once a second: registration files, then zmx | 1 | `zmx list`, without the lock |
| Accept | 1 for each live launch | new connections |
| Connection | 1 for each connection | the client, without the lock |

All of them share one database connection, guarded by the lock (DEC-011). Each thread binds Postmodern's `*database*` to it. A trial with 50
threads and 2000 transactions ran without errors. The listen backlog is 128: with 16, half of 50 simultaneous clients were refused.

### Failures

- **One bad launch or request** is logged and skipped. The check continues with the next launch.
- **The database connection is lost:** the broker exits with an error, and its service manager starts it again (DEC-011).
- **The check thread stops unexpectedly:** the broker exits too. Otherwise it would look healthy and register nothing.
- **SIGTERM:** close the sockets, finish the current transaction, exit 0, and leave every file in place.

<!-- doctrine:section sec-5 -->
## 5. The TypeScript client library

Adapters and hooks use this library and write no protocol code of their own. It has no runtime dependencies.

| Module in `client/` | Owns |
|---|---|
| `protocol.ts` | Message types, building requests, checking answers. Pure. |
| `lines.ts` | Splitting a stream into lines |
| `connection.ts` | Connecting, reconnecting, matching answers to requests |
| `report.ts` | One short connection for a hook |
| `main-session.ts` | The main-session rule. Pure. |

```ts
/** Connects in the background. Never throws because postal is missing. */
export function connectAdapter(options: {
  socketPath: string | undefined; // POSTAL_SOCKET; undefined or blank means no socket (DEC-003)
  wake?: "any" | "conversation";
  onState?: (state: "no-socket" | "connecting" | "connected") => void;
}): {
  reportConversation(conversation: string): Promise<void>;
  close(): Promise<void>;
};

/** For hooks: connect, report, disconnect. Resolves to false if postal could not be reached. */
export function reportConversation(socketPath: string | undefined, conversation: string): Promise<boolean>;

/** The conversation that a Claude or Codex hook event reports, or undefined if it is not the main session's. */
export function mainConversation(event: HookEvent): string | undefined;
```

**Connecting.** It tries every 500 ms, and treats every error alike: no socket file, nobody listening, or `EAGAIN` from a full backlog. The
timers do not keep the process alive, so a harness that closes its adapter is not held up.

**Requests while disconnected** wait for the connection. If the connection is lost before an answer arrives, the request is sent again with the
same ID, in the original order. After 10 s without an answer it fails, and the caller is told.

**Hooks** try once and give up after 1 s in total. The harness waits for its hooks, so a report is worth less than a quick start. A report that is
lost while the broker is down is corrected by the next prompt, which reports the conversation again.

**The main-session rule** (brief §4) runs here, because only the hook sees the event that it needs. An event counts if it is `SessionStart` or
`UserPromptSubmit`, has no `agent_id`, and its `transcript_path` contains its `session_id`. The broker believes the report, as it believes the
rest of what an adapter says about its own launch. pi's extension has no background sessions, and calls `reportConversation` directly.

**The current conversation changes only through a report.** `hello` carries no conversation, so an old adapter that reconnects cannot change it.

<!-- doctrine:section sec-6 -->
## 6. Tests and code impact

### Levels

| Level | Covers | Needs |
|---|---|---|
| Core, Lisp | Every row of the tables in sections 2, 3 and 4 | Nothing. Within POL-001's 5 s for unit tests. |
| Client, `node --test` | The client modules. `connection.ts` against a small server in the test. | Nothing |
| Broker modules | Store and migrations; files and links; line reader; `zmx list` time limit | Scratch database, directory or socket |
| End to end | The few cases below | The real broker process, a scratch database, the stub launcher and the real client library |

The fake zmx is a script named `zmx`, placed first on `PATH`. It prints a file that the test controls. The broker's check interval is a setting,
and tests use 50 ms. The whole gate stays within 30 s (POL-001).

### Key tests

**Core**

- A launch missing from one list stays live. Missing from two in a row, it is gone. An unknown answer between two misses starts the count again.
- Another pid or creation time under the same name is gone at once.
- An unreachable session, a failed list and unreadable text retire nothing. A command with a newline hides no session.
- The same run read twice keeps the conversation. Another run clears it.
- The registration of a retired launch never makes it live.
- IDs such as `../../x`, names with spaces, and paths that are too long are refused.

**Broker modules**

- Retirement deletes only the known files, does not follow a link, and keeps the registration file while the directory is not empty.
- A 2 MiB line is refused without being held in memory.
- A failure before the commit leaves the database and memory unchanged and carries out no effect.
- Two threads that read a registration while it is being replaced never end with the older run.

**End to end**

| Case from brief §8 | Test |
|---|---|
| Broker restarts | Two launches keep their conversations and their own sockets, and a retired one stays retired |
| Broker starts after the harness | The adapter connects without being restarted |
| Adapter starts with the broker down, or with no socket | It answers at once |
| A new attachment connects, then the old one disconnects | The launch stays connected |
| An old conversation's adapter reconnects, also across a restart | The current conversation is unchanged |
| A name is reused | The old socket is gone, and the new launch has no conversation |
| A client stalls halfway through a line | Another client is served, and no transaction is open |

Two cases need no end-to-end test. *A background thread reports a conversation* is a test of `mainConversation`. *A sender in a private PID
namespace changes no state* holds because no message has a pid, and the core tests show that an unknown field is refused.

### Code impact

| Path | Change |
|---|---|
| `broker/postal-broker.asd` | Systems for the core, the broker and their tests |
| `broker/core/`, `broker/src/` | New: the modules of section 4 |
| `broker/migrations/` | New: the first migration |
| `broker/t/` | Tests. `with-test-database` also applies the migrations. |
| `broker/scripts/` | Lint covers the new systems. New: a script that starts the broker. |
| `client/` | New: the library and its tests |
| `protocol/examples/` | New |
| `tests/` | New: stub launcher, fake zmx, end-to-end tests |
| `flake.nix` | Add `jzon` |
| `justfile`, `package.json`, `tsconfig.json`, `eslint.config.js` | Client and end-to-end tests join the gate |
| `docs/development.md` | The new tests. One shared, locked database connection replaces "each thread needs its own". |
| `docs/brief-v0.1.md` | See below |

### Changes to the brief

| Section | Change |
|---|---|
| §3 | Launches are registered by file and retired from `zmx list`. The admin socket is only for `postal cap` (DEC-006). |
| §4 | Project, worktree, harness and confinement come from the latest registration (DEC-005). A launch ends only when it has gone. A request without a conversation is an error (DEC-008). |
| §6 | A Codex wake before the first prompt stays `waiting` (DEC-010). |
| §7 | Remove LISTEN/NOTIFY: one process with one connection has nobody to notify (DEC-011). |
| §9 | IMP-001 (real launchers) comes between steps 3 and 4. |
| §10 | Answer the three "Step 3 design" questions. |

### Left for later

- Running the broker as a user service, before step 4.
- Whether pi's extension can put its conversation ID on a tool call: check before step 4 builds on it.

