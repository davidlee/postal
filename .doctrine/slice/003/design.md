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
    proc["/proc"]
    broker["broker<br/>(Common Lisp)"]
    db[(PostgreSQL)]
  end
  subgraph jail["jail, or plain host process"]
    client["client library<br/>(TypeScript)"]
    harness["harness<br/>(stub here)"]
  end
  launcher -- "1 asks for its ID" --> zmx
  launcher -- "2 creates" --> dir
  launcher -- "3 writes" --> reg
  launcher -- "4 becomes" --> jail
  broker -- "reads" --> reg
  broker -- "checks each process" --> proc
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
├── registrations/<launch-id>.json 0600  written by the launcher; never visible in a jail
└── launches/<launch-id>/         0700   created by the launcher; the only part mounted in the jail, read-only
    └── postal.sock               0600   created by the broker
```

- There is no fallback to `/tmp` (DEC-009).
- The broker and the launcher find the directory by the same rule, and whichever comes first creates it. Both set the modes shown
  explicitly, whatever the umask.
- **One broker for each directory, and one for each database.** A second broker on the same directory cannot take `broker.lock`. A second one on
  the same database cannot take the advisory lock there, which PostgreSQL releases when the connection ends. Either way it exits with an error,
  before it changes anything. Otherwise a development broker could replace the sockets of the real one, or retire its launches.
- **Stopping the broker removes nothing.** The jails have these directories mounted, and a directory that is deleted and created again is
  not the one they see. A systemd unit must therefore not manage this path with `RuntimeDirectory=`.

### Registration file

```json
{
  "version": 1,
  "run": "5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5e",
  "boot": "c1d7e0a4-3b52-4f0e-8a86-2f4f0b7d9e11",
  "pid_namespace": 4026531836,
  "start_ticks": 48211734,
  "project": "postal",
  "worktree": "/home/david/dev/postal",
  "harness": "claude",
  "confinement": "jailed"
}
```

| Field | Meaning |
|---|---|
| `run` | A random UUID, new each time a harness starts. The harness gets it too, as `POSTAL_RUN`. |
| `boot` | The content of `/proc/sys/kernel/random/boot_id`, new at each boot |
| `pid_namespace` | The number in the link `/proc/self/ns/pid`. Pids mean something only within one namespace. |
| `start_ticks` | When the session's process started: field 22 of `/proc/PID/stat`. A later process with the same pid has another value. |
| `worktree` | The root of the git worktree that the harness starts in, as an absolute path on the host. Outside a repository, the start directory. Groups depend on this field, and two worktrees can have the same directory name. |
| `project` | The directory name of the main repository, also for a linked worktree (RSK-002). Outside a repository, the start directory's name. |
| `harness` | A name such as `claude`: a lower-case letter, then up to 31 lower-case letters, digits or `-`. The broker needs no list of harnesses, because it treats them all alike. |
| `confinement` | `jailed` or `unjailed`, nothing else. Recipients rely on it. |

The middle three and the pid in the launch ID name one process for good: the one that zmx started for the session. They do not depend on
the clock. Runs of one launch share that process, so a file that names another process than the stored one is a bad file.

All fields are required. `project` is at most 200 characters, and no field may hold control characters.

**Launch ID.** It comes from the file name, never from the content. Example: `postal.2@1707857-1797296380`. The launcher and the broker both
apply this rule:

- **Name:** letters, digits, `.`, `_` and `-`, not starting with `.`. zmx itself also accepts spaces and `@`.
- **Then** `@`, the pid, `-` and the creation time, both in digits.
- **Length:** the path of the launch's socket is at most 107 bytes, the limit on Linux. The launcher also checks the path that the harness
  will see, if the jail mounts the directory elsewhere.

A launch that breaks the rule gets no messaging.

**Reading the file.** The broker reads at most 16 KiB, from a regular file, and does not follow links. It opens the file without blocking and
then checks its kind, because opening a named pipe would otherwise stop the thread. It silently skips names that start with
`.`, which are files still being written. It skips any other file that breaks a rule, and logs it once for each inode and modification time,
so a corrected file is read again (DEC-009).

**Versions.** The launchers and the broker are upgraded separately. The broker ignores fields that it does not know, because it has no way
to answer the launcher. New optional fields therefore keep the version. It skips and logs a file with a newer version.

### What a launcher must do

1. Go on only if it runs under zmx, `XDG_RUNTIME_DIR` is set and `POSTAL_SOCKET` is **unset**. Set but blank means that an agent started
   this harness (DEC-003, DEC-009).
2. Check that `/proc` belongs to its own PID namespace, by the broker's rule ("States" below). If not, there is no messaging. Then find its
   launch ID: the line of `zmx list` whose name is `ZMX_SESSION` and whose pid is **the launcher itself or one of its
   ancestors**. It is the launcher itself when the session was started with the launcher as its command. Wait at most 5 s, because `zmx list` can hang. Check the ID against the rule above. The name alone is not enough: a shell can carry the variables of
   another session, or of another zmx directory that has the same name.
3. Create `launches/<launch-id>/` if it is missing. Never replace it: an earlier run's jail may still have it mounted.
4. Make a new run ID, and read the three process fields from `/proc`. Write the registration to a temporary file whose name starts with `.`,
   then rename it into place. Take the project and worktree from git, not from zmx's `project` label, which keeps its first value when the
   shell moves. Wait at most 5 s for git. If it fails, or the repository has no worktree, there is no messaging: only "outside a repository" falls
   back to the start directory.
5. Mount only that directory in a jail, read-only. Set `POSTAL_SOCKET` to the socket's path as the harness will see it, and `POSTAL_RUN` to the
   run ID.
6. Start the harness in every case. If an earlier step failed or timed out, start it with neither variable.

A session line of `zmx list` starts with two spaces, or with `→ ` for the session that asks. The launcher ignores lines that it cannot read,
because a newline in a session's command splits its entry.

### States

```mermaid
stateDiagram-v2
  [*] --> Waiting: registration file found
  Waiting --> Live: its process is running
  Waiting --> [*]: gone, files deleted
  Live --> Live: new run, facts replaced and conversation cleared
  Live --> Retired: gone
  Retired --> [*]: files deleted, row kept
```

This shows what the broker believes about one launch. Only `Live` and `Retired` are stored. A launch that leaves `Live` never returns.

**Once a second** the broker checks every launch that is live or has a registration file. It looks in `/proc` for the process that the stored
row names, or the file if nothing is stored. The first matching row applies:

| What the broker finds | Conclusion |
|---|---|
| The broker runs in another PID namespace than the registered one | Unknown |
| The boot is another than the registered one | **Gone** |
| `kill` with signal 0, which sends nothing, fails with `ESRCH`: no process has the pid | **Gone** |
| `/proc/PID/stat` is missing or cannot be read, or `/proc` belongs to another PID namespace than the broker's own | Unknown. The process may be hidden, or may have ended just now; then the next check says so. |
| The start time is another | **Gone** |
| Anything else | **Present** |

**Unknown changes nothing.** Retirement cannot be undone: it deletes the directory that the jail has mounted, and from step 4 it strands
mail. The first row comes first because a broker started in a jail sees almost no processes, and would otherwise retire every launch.

**Whose `/proc` it is** shows in the line `NSpid` of `/proc/self/status`: it has exactly one number when `/proc` belongs to the reader's own PID
namespace. In another one's `/proc`, the same pid is another process, with a start time that says nothing about the registered one.

**The process state is not used.** A process that has ended keeps its pid, in state `Z`, until its parent clears it away. zmx does that
once the session has ended (after about half a second in a trial), and the next check retires the launch. Until then it counts as present. The state alone would mislead: a program whose
first thread has ended also shows `Z` while its other threads work.

**Why not poll `zmx list`?** It can do harm. When a connection is refused, zmx 1.0.2 deletes the session's socket by name, and a session that is
just starting refuses connections for a moment. Postal would run that risk every second (DEC-006). The process is also the better evidence: it
ends with its session in every ordinary case, and it stays when the zmx daemon hangs. Trials showed both. Reading `/proc` also never waits for another process.

### Events

- **Becomes live.** Store the launch and its facts, then open its socket.
- **A live launch has no open socket,** whatever the reason: the broker has just started, or opening it failed. Each check tries again. A
  stale socket file from an earlier broker is removed first. If the launch's directory is missing, the broker logs it once and does not
  create it, because a jail would not see the new one.
- **New run.** When `run` differs from the stored one, replace the stored run ID, project, worktree, harness and confinement, and
  clear the current conversation (DEC-005). From step 4 that also clears the role, refs and summary. The same `run` changes nothing, so
  reading a file twice is safe. The broker also reads the file at **every** `hello`, from hooks as well as adapters, before it
  handles any other request. A hook can connect before the adapter, and the conversation that it reports must not be cleared afterwards.
- **An earlier run speaks late.** Its harness may be suspended in the shell, or its last report may still wait on the socket. `hello` names the
  client's run, and the broker refuses a conversation from any run but the stored one. The file is written before its harness starts, so a run
  that differs is always an earlier one.
- **Reading is part of the change.** The broker reads a registration file and applies it while it holds its lock (section 4). Otherwise one
  thread could apply an old version of the file after another had applied the new one.
- **Retires.** Mark it retired in one transaction. Then close its connections and socket, and delete the socket, the directory and, last,
  the registration file. The broker deletes only these names, and the directory only if it is empty. While the directory remains, so does the
  file, and the broker tries again each second, logging the problem once. If the file had already disappeared, the broker does not find the
  launch again, and a directory that is not empty stays until the next reboot.
- **The file of a retired launch is found.** The launch stays retired. The broker finishes deleting its files, for example after it stopped
  halfway.
- **Broker starts.** In this order: take `broker.lock`; connect to the database and take its lock; apply migrations; then start the checks. The
  first check applies new runs, retires what ended in the meantime, finishes interrupted deletions and opens the sockets of live launches.
- **The registration file disappears** while the launch is live: nothing changes. The stored facts are enough.

### Limits accepted

- A new launch waits up to about a second for its socket. The adapter retries (section 5).
- If `zmx list` takes over 5 s when a harness starts, that run has no messaging. Starting the harness again registers it.
- The launcher relies on zmx's text output, checked with 1.0.2. If another version changes it, new runs have no messaging. Live launches are not
  affected.
- The launcher's own `zmx list` can still delete the socket of a session that is starting. That is one call for each harness start, like a user's
  own `zmx list`.
- If the zmx daemon crashes and the session's process ignores the hangup signal, the launch stays live until that process ends.
- A broker in a time namespace of its own would read other start times and retire live launches. Nothing here starts one that way.
- If a name, a pid and a creation second all came back after a reboot, the new launch would have no messaging. The clock would have to be set
  back for that.
- A launcher that stops between steps 3 and 4 leaves an empty directory until the next reboot.
- Two harnesses at once in one launch share its mailbox. The later registration sets the facts, and only the later run can set the conversation
  or be woken.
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
{"type":"hello","id":"0d5c…","version":1,"run":"5f0c…","role":"adapter","instance":"77aa…","started":1797296391250,"wake":"conversation"}
{"type":"result","id":"0d5c…","value":{"launch":"postal.2@1707857-1797296380"}}
{"type":"report-conversation","id":"91be…","conversation":"0199c1f2-…"}
{"type":"error","id":"91be…","code":"bad-message","message":"unknown field: foo"}
```

| Field | Rule |
|---|---|
| `version` | `1` |
| `id` | A random UUID, new for each request. The broker refuses any other form. The answer repeats it. Sending a request again after a lost connection uses the same ID. From step 4 the broker stores it with `send`, `reply` and `ack`, so one ID both matches the answer and makes the retry safe. |
| `run` | The run that the client belongs to, from `POSTAL_RUN`. A UUID, required for both roles. |
| `role` | `adapter` or `hook` |
| `instance`, `started` | Required for adapters, refused for hooks. A random UUID and the start time of the adapter's process, in milliseconds since 1970. Both stay the same across reconnects. |
| `wake` | Optional for adapters, refused for hooks. `any`: it can be woken. `conversation`: only with a known conversation ID, as in Codex (DEC-010). Left out: it cannot be woken. Step 5 uses it, and gives each wake 30 s for its result (DEC-007). |
| `conversation` | 1 to 200 characters, none of them control characters |

Nothing in a message names the sender. The broker knows the launch from the socket (ADR-001). `run` only tells the runs of that launch apart.

**Only the latest run speaks for the launch.** In this slice that covers `report-conversation`. In steps 4 and 5 the same rule, and the same error
`old-run`, cover everything that concerns the current conversation: claims, requests that say `current`, and turn reports. The mailbox stays shared.

Both roles may send `report-conversation`: hooks for Claude and Codex, the adapter for pi.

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
| A second `hello` | `bad-message` |
| A conversation is reported by an earlier run | `old-run` |
| The launch has retired | `retired`, then close |
| A bug or a failed query, while the store still works | `internal`. The details go to the log only. |

**Two cases get no answer, and the connection ends.** When the store is lost, nobody knows whether the transaction was committed, and `internal`
would claim that nothing changed. When the broker is stopping, it starts on no further request. The client sends the request again.

When a message has no valid `id`, the error has `"id":null`. Any condition raised while parsing counts as `bad-json`: the number `1e400`, for
example, raises an arithmetic error in jzon, not a parse error.

**Limits.** A launch can have 64 connections, counted one by one even if two have the same `instance`. One more gets `too-many-connections` and is closed. A client that does not take an answer within
5 s is closed. A client that stops halfway through a line may stay: it holds one thread, and no lock or transaction.

**Reports can arrive out of order.** Within one run, the last report to arrive wins. Two hooks that run at almost the same time could leave the older
conversation current until the next prompt. This is accepted. An optional ordering field could be added later without a new version.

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
  main["main<br/>settings, start, log, signals"] --> broker
  main --> store
  main --> files
  broker["broker<br/>state lock, check, requests, stop"] --> store["store<br/>PostgreSQL"]
  broker --> files["runtime-files<br/>directory, registration files"]
  broker --> procs["processes<br/>reads /proc"]
  broker --> server["socket-server<br/>listen, read lines, write lines"]
  store --> core
  files --> core
  procs --> core
  server --> core
  broker --> core["core<br/>pure"]
  main --> core
```

An arrow means "depends on". `store`, `runtime-files`, `processes` and `socket-server` do input and output, decide nothing, and do not know each
other (DEC-012). Not shown: `condition-text`, a helper that depends on nothing.

| Module | Owns |
|---|---|
| `core/json` | Octets → one JSON object |
| `core/fields` | Field rules and character classes that the other core modules share |
| `core/launch-id` | The launch ID rule: parse, print, check |
| `core/registration` | Text of a registration file → registration, or the reason that it is bad |
| `core/process` | What `/proc` says, and the process that a launch names → `:present`, `:gone` or `:unknown` |
| `core/protocol` | Line → request or error; answer → line |
| `core/attachments` | The set of attachments: add, remove, is a launch connected, which adapter to prefer |
| `core/decide` | State and input → facts, new memory and effects |
| `condition-text` | The text of a condition, for a log line or a reason. `runtime-files`, `socket-server`, `broker` and `main` use it. |
| `store` | The connection and its advisory lock, migrations, reading a launch, storing facts |
| `runtime-files` | `broker.lock`, reading registrations safely, deleting a launch's files |
| `processes` | Reading the boot, the PID namespace and `/proc/PID/stat`. A process can choose its name, which that file shows in parentheses, so the fields are counted from the last `)`. |
| `socket-server` | One socket for each launch and which of them are open, the bounded line reader, write time limits |
| `broker` | The state lock, the check of all launches, the requests, carrying out effects, the stop |
| `main` | Settings, start, log, signals and exit. Its thread runs the check once a second. |

`core` is an ASDF system of its own, `postal-broker/core`, and depends only on jzon. Its tests run in a fresh Lisp process that loads nothing
else, so a use of PostgreSQL or sockets in the core fails the build. Each module is one Lisp package with an explicit export list.

### One path for every change

```
holding the state lock:
  begin
    read the launch's row, and its registration file if the input is a check or a hello
    look for its process if the input is a check
    (decide state input)  →  facts, new memory, effects
    store the facts
  commit
  replace the launch's state in memory
after releasing it:
  carry out the effects, in order
```

`state` has three parts: the stored row; the memory, which is the attachments; and whether the launch's socket is open.
`decide` returns the new memory too, so no rule lives outside the core.

**Whether the socket is open is asked, not remembered.** The broker asks `socket-server` each time. An effect runs after the commit and can
fail, so a flag set by `decide` could be wrong. Only the check thread opens these sockets. It also closes them, and the stop does so in the same
thread, after the last check. There is one exception: an accept thread that fails closes its own launch's socket. A check that has just seen that
socket open then does nothing, and the next one opens it again.

If anything fails before the commit, nothing is stored, memory is unchanged and no effect is carried out. *The state lock* is the mutex of DEC-011. It is not the file `broker.lock`, which keeps out a second broker.

**Check.** The input is the registration file (good, bad or absent) and the conclusion about the process. The first matching row applies:

| Stored | Process | File | Facts | Effects |
|---|---|---|---|---|
| Retired | any | any | | delete the files |
| Live | gone | any | `launch-retired` | close the connections and socket, delete the files |
| Live | anything else | good, with another `run` | `run-started` | open the socket if it is not open |
| Live | anything else | any other | | open the socket if it is not open |
| Nothing | present | good | `launch-registered` | open the socket |
| Nothing | gone | good | | delete the files |
| Nothing | any | any other | | |

The last row includes a good file whose process is unknown: nothing is stored until the process has been seen.

**Requests and connections:**

| Input | Case | Facts | Effects |
|---|---|---|---|
| Any request | Retired | | answer `retired`, close |
| Hello | The file has another `run` | `run-started` | answer |
| | Otherwise | | answer |
| Conversation reported | By another run than the stored one | | answer `old-run` |
| | It differs from the stored one | `conversation-changed` | answer |
| | It is the same | | answer |
| Connection closed | | | |

The first matching row applies. The connection keeps the run that its `hello` named, and passes it with each request.

A `hello` from an adapter also attaches it, and its closing detaches it, both in memory. Each connection is one attachment. The preferred adapter is
the one with the latest `started` among those of the stored run, and between equals the one that connected last. An adapter of an earlier run
keeps the launch connected, but is never preferred, so a wake cannot reach a suspended harness. There may be no preferred adapter; a wake then waits.

**An effect that fails needs no record of its own.** The next check sees a live launch without a socket, or a retired one with files, and tries
again. Start-up runs the same check. An effect that answers a client is not
repeated: the client sends its request again.

**Durable state is never cached.** The broker reads the row each time, so memory and database cannot disagree. Memory holds only what a
restart should lose.

**To log a lasting problem once,** the broker remembers what it has logged: the path, inode and modification time of a bad file, or the launch
whose directory is missing or cannot be deleted. This is not part of `state`, because no decision depends on it. After a restart it logs them again.

### Facts

Each fact is also one line in the log, with the launch ID.

| Fact | Carries, besides the launch ID |
|---|---|
| `launch-registered` | boot, PID namespace, start ticks, run, project, worktree, harness, confinement |
| `run-started` | run, project, worktree, harness, confinement, and the cleared conversation as null. From step 4, also the cleared role, refs and summary. |
| `conversation-changed` | conversation ID |
| `launch-retired` | the evidence: `process-ended` or `rebooted`. It is written to the log only. |

The v0.2 brief plans an event journal with named streams, appended in the same transaction as the rows. Two rules let these facts become its
events without a change to `decide`:

- **A fact is complete.** It carries every new value, so a reader needs neither the row nor the input that caused it.
- **A fact concerns one launch,** so it belongs in one stream.

Until then the rows are the only record, and a change overwrites the old value. The journal will not know what happened before it was added. The
log may show it, but is no record: a line that cannot be written at once is dropped, so that no change waits for the log's reader. No decision
depends on the log.

### Tables

```sql
create table launches (
  id              text primary key,
  registered_at   timestamptz not null default now(),  -- first registration; a new run leaves it
  retired_at      timestamptz,
  boot            uuid not null,                       -- these three and the pid in the ID name the process
  pid_namespace   bigint not null,
  start_ticks     bigint not null,
  run             uuid not null,
  project         text not null,
  worktree        text not null,
  harness         text not null,
  confinement     text not null check (confinement in ('jailed', 'unjailed')),
  conversation    text,
  conversation_at timestamptz,                         -- last change, not last report
  check ((conversation is null) = (conversation_at is null))
);
```

The name and the pid are part of the ID and are not stored again.

Migrations are files `broker/migrations/NNNN-name.sql`. Each runs in its own transaction, which also records its number in
`schema_migrations`. The broker refuses to start on a database with a newer migration than it has.

### Threads

| Thread | Number | Waits for |
|---|---|---|
| Check, once a second | 1 | nothing but the lock and the database |
| Accept | 1 for each live launch | new connections |
| Connection | 1 for each connection | the client, without the lock |

All of them share one database connection, guarded by the state lock (DEC-011). Each thread binds Postmodern's `*database*` to it. A trial with 50
threads and 2000 transactions ran without errors. The listen backlog is 128: with 16, half of 50 simultaneous clients were refused.

### Failures

- **One bad launch or request** is logged and skipped. The check continues with the next launch.
- **The database connection is lost:** the broker exits with an error, and its service manager starts it again (DEC-011).
- **The database hangs without disconnecting:** there is no limit. Every change, the check and the stop wait for it.
- **A connection cannot be detached:** the next check tries again, so no attachment outlives its connection for long.
- **The check thread stops unexpectedly:** the broker exits too. Otherwise it would look healthy and register nothing.
- **SIGTERM:** finish the current transaction and its effects, close the sockets and exit 0. No file is deleted because of the stop.

**Closing from another thread.** The broker calls `shutdown` on a socket before it closes it. In a test with SBCL, `close` alone left a thread
that was reading the socket blocked, and `shutdown` woke it.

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
  run: string | undefined; // POSTAL_RUN; without it there is no connection either
  wake?: "any" | "conversation";
  onState?: (state: "no-socket" | "connecting" | "connected") => void;
}): {
  reportConversation(conversation: string): Promise<void>;
  close(): Promise<void>;
};

/** For hooks: connect, report, disconnect. Resolves to false if postal was not reached or refused the report. */
export function reportConversation(options: {
  socketPath: string | undefined;
  run: string | undefined;
  conversation: string;
}): Promise<boolean>;

/** The conversation that a Claude or Codex hook event reports, or undefined if it is not the main session's. */
export function mainConversation(event: HookEvent): string | undefined;
```

**Connecting.** It tries every 500 ms, and treats every error alike: no socket file, nobody listening, or `EAGAIN` from a full backlog. The
timers do not keep the process alive, so a harness that closes its adapter is not held up. For the same reason, data that the broker does not take
within 300 ms ends the connection. Step 4 sends longer messages, and must look at this limit again.

**Requests while disconnected** wait for the connection. If the connection is lost before an answer arrives, the request is sent again with the
same ID, in the original order. After 10 s without an answer it fails, and the caller is told. Without a socket path or
a run, it fails at once.

**Times are parameters** of `connection.ts` and `report.ts`, with the values here as defaults, so that tests need not wait for them. The 300 ms above are fixed.

**Hooks** try once and give up after 1 s in total. The harness waits for its hooks, so a report is worth less than a quick start. A report that is
lost while the broker is down is corrected by the next prompt, which reports the conversation again.

**The main-session rule** (brief §4) runs here, because only the hook sees the event that it needs. An event counts if it is `SessionStart` or
`UserPromptSubmit`, has no `agent_id`, and its `transcript_path` contains its `session_id`. The broker believes the report, as it believes the
rest of what an adapter says about its own launch. pi's extension has no background sessions, and calls `reportConversation` directly.

**Only a report sets the current conversation.** `hello` carries none, so an adapter that reconnects cannot bring an old one back. A `hello` can
make the broker notice a new run, which clears the conversation (section 2).

<!-- doctrine:section sec-6 -->
## 6. Tests and code impact

### Levels

| Level | Covers | Needs |
|---|---|---|
| Core, Lisp | Every row of the tables in sections 2, 3 and 4 | Nothing. Within POL-001's 5 s for unit tests. |
| Client, `node --test` | The client modules. `connection.ts` against a small server in the test. | Nothing |
| Broker modules | Store and migrations; files and links; line reader; real processes in `/proc` | Scratch database, directory or socket |
| End to end | The few cases below | The real broker process, a scratch database, the stub launcher and the real client library |

Only the stub launcher asks zmx. The fake one is a script named `zmx`, placed first on `PATH`, and prints a file that the test controls. The session's
process is real: the test starts one, runs the stub launcher below it, and ends it to retire the launch. The broker's check interval and time limits are
settings, and tests use short ones. The whole gate stays within 30 s (POL-001).

### Key tests

**Core**

- A missing process, another start time and another boot each mean gone. An ended process that its parent has not cleared away is present.
- Another PID namespace retires nothing, even with another boot. Nor does a process that exists but is missing from `/proc`.
- A process whose name holds spaces and `)` is read correctly.
- A report from an earlier run is refused and leaves the conversation alone, on an old connection as well as a new one.
- With an adapter of an earlier run and none of the stored run, the launch is connected and no adapter is preferred. A later `started` does not
  change that.
- A registration that names another process than the stored one changes nothing.
- The same run read twice keeps the conversation. Another run clears it.
- The registration of a retired launch never makes it live.
- A live launch without an open socket gets another attempt at each check.
- Any request for a retired launch is answered `retired`.
- IDs such as `../../x`, names with spaces, and paths that are too long are refused.

**Broker modules**

- Retirement deletes only the known files, does not follow a link, and keeps the registration file while the directory is not empty.
- A named pipe in the registration directory is skipped and blocks nothing.
- A second broker on the same directory exits. So does one on another directory with the same database, before it applies a migration.
- A database with a newer migration is refused.
- A start after an interrupted retirement finishes the deletion.
- After a failed attempt to open a socket, the next check opens it.
- Retirement wakes and ends the threads that wait on that launch's sockets.
- A hook's `hello` applies a new run, and the conversation that it then reports survives the adapter's `hello`.
- No `hello` in time, a wrong version, a 65th connection and a client that does not read are each refused or closed as section 3 says.
- A 2 MiB line is refused without being held in memory.
- A failure before the commit leaves the database and memory unchanged and carries out no effect.
- Two threads that read a registration while it is being replaced never end with the older run.

**Stub launcher**

- With the same session name in two zmx directories, it registers only the one whose process is its ancestor. With no such process, the harness
  starts with neither variable.
- Started directly as the session's command, it registers.

**End to end**

| Case from brief §8 | Test |
|---|---|
| Broker restarts | Two launches keep their conversations and their own sockets, in the same directories, and a retired one stays retired |
| Broker starts after the harness | The adapter connects without being restarted, through the directory that existed before |
| Adapter starts with the broker down, or with no socket | It answers at once |
| A new attachment connects, then the old one disconnects | The launch stays connected |
| An old conversation's adapter reconnects in the same run, also across a restart | The current conversation is unchanged |
| A name is reused | The old socket is gone, and the new launch has no conversation |
| A client stalls halfway through a line | Another client is served, and no transaction is open |

*The same directory* means the same device and inode, compared with a handle that the test holds open from before the broker starts. A stub that only
follows the path would also connect through a new directory, which a jail could not see.

Two cases need no end-to-end test. *A background thread reports a conversation* is a test of `mainConversation`. *A sender in a private PID
namespace changes no state* holds because no message has a pid, and the core tests show that an unknown field is refused.

### Code impact

| Path | Change |
|---|---|
| `broker/postal-broker.asd` | Systems for the core, the broker and their tests |
| `broker/core/`, `broker/*.lisp` | New: the modules of section 4 |
| `broker/migrations/` | New: the first migration |
| `broker/t/` | Tests. `with-test-database` also applies the migrations. |
| `broker/scripts/` | Lint covers the new systems. New: a script that starts the broker. |
| `client/` | New: the library and its tests |
| `protocol/examples/` | New |
| `tests/` | New: stub launcher, fake zmx, end-to-end tests |
| `flake.nix` | Add `jzon` and `git` |
| `justfile`, `biome.json`, `tsconfig.json`, `eslint.config.js` | Client and end-to-end tests join the gate |
| `docs/development.md` | The new tests. One shared, locked database connection replaces "each thread needs its own". |
| `docs/brief-v0.1.md` | See below |

### Changes to the brief

| Section | Change |
|---|---|
| §3 | Launches are registered by file, and retired when their process ends. The admin socket is only for `postal cap` (DEC-006). |
| §4 | Project, worktree, harness and confinement come from the latest registration (DEC-005). A launch ends only when it has gone. A request without a conversation is an error (DEC-008). |
| §6 | A Codex wake before the first prompt stays `waiting` (DEC-010). |
| §7 | Remove LISTEN/NOTIFY: one process with one connection has nobody to notify (DEC-011). |
| §9 | IMP-001 (real launchers) comes between steps 3 and 4. |
| §10 | Answer the three "Step 3 design" questions. |

### Left for later

- Running the broker as a user service, before step 4.
- Whether pi's extension can put its conversation ID on a tool call: check before step 4 builds on it.

