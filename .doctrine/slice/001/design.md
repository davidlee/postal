<!-- doctrine:section sec-1 -->
## 1. What this slice builds, and where it stops

Postal will deliver mail between coding agents (Claude Code, Codex, pi). For mail to be useful an
idle agent must start a turn when mail arrives, without anyone typing into its terminal. Nobody has
shown that this works on this host for any of the three harnesses. This slice finds out. It
builds throwaway stubs, runs hand probes, and records each result as an evidence record (EVD).
Nothing built here is postal's real broker or adapter design.

The research round (`research/research.md`) found a documented, non-PTY wake path for every
harness. The probes test whether each works here. They also record what each harness reports at
its boundaries:

- **conversation switch:** whether a hook or event reports `/resume`, `/clear` (or the
  equivalent) with the new conversation id;
- **end of turn:** which session id the end event carries (CHR-001's "identity in the end hook");
- **interrupt:** whether Esc fires an interrupt event, which id it carries, and whether any end
  event fires too;
- **reachability:** whether a probe socket can be reached from inside `jpi`, and from Codex's
  shell sandbox.

**In the slice:** a stub broker on the host; one Unix socket per probe launch (DEC-001); per-harness
stubs (stdio MCP servers, hook scripts, a pi extension); a temporary mount in postal's `flake.nix` so the real
`jpi` jail can see a probe socket; about 11 EVD records.

**Not in the slice:** the real broker, schema, Postgres, CLI or adapters; PTY injection; Claude or
Codex inside jails; any change under `~/flakes`.

```mermaid
flowchart LR
  op([operator]) -- "open / wake / close" --> broker[stub broker<br/>host, stdin-driven]
  broker -- "one socket per launch<br/>$ROOT/&lt;launch&gt;/probe.sock" --> sockets[(launch sockets)]
  subgraph host
    cl[Claude Code] --- clmcp[claude-stub<br/>stdio MCP child] & clhook[hook.ts]
    cx[Codex TUI --no-daemon] --- cxmcp[codex-stub<br/>stdio MCP child] & cxhook[hook.ts]
  end
  subgraph jpi jail
    pi[pi] --- piext[postal-probe.ts<br/>extension]
  end
  clmcp & clhook & cxmcp & cxhook --> sockets
  piext -- "/run/postal/probe.sock<br/>(ro dir bind)" --> sockets
  clmcp -. "(a) inbox post" .-> cl
  clhook -. "(b) asyncRewake exit 2" .-> cl
  clmcp -. "(c) channel notification" .-> cl
  clhook -. "(d) Stop block, only if a–c fail" .-> cl
  cxmcp -. "codex queue" .-> cx
  piext -. "sendMessage triggerTurn" .-> pi
```

**The broker-driven wake path.** Solid edges are socket connections to the stub broker. Dotted
edges are the wake mechanisms under test; each one is a separate probe. In the broker-driven
probes the adapter runs as a child of its harness, or inside its jail, and the broker only pushes
a `wake` line down the adapter's connection. It never reaches into a harness itself.

Some probes do not use this path. The Codex host-shell baseline runs `codex queue` by hand from
a host shell (section 4). The reachability checks connect to a probe socket from inside `jpi`
and from Codex's sandboxed shell (section 6). The boundary observations are read from hook and
event logs, not from wakes.

**Governing records:** DEC-001 (the socket is the identity), CON-001 (end events are not
guaranteed; idle is not the same as awaiting approval), CHR-001 (the questions to answer), RV-001
F-4/F-5/F-9/F-11 (probe order and scope), zmux CON-003 (live checks by hand, recorded as evidence).

<!-- doctrine:section sec-2 -->
## 2. Stub broker and wire protocol

The broker-driven probes share one broker and one wire format. The aim is the least code that
gives a clean evidence trail.

**Runtime.** TypeScript run directly by Node (`node file.ts`, built-in type stripping). No build
step and no npm dependencies, so the same files run on the host (Node 26) and inside `jpi`
(Node 24). All stubs import one module, `spikes/wire.ts`.

**Scratch directory.** `$SCRATCH` is `~/.local/state/postal-spikes`, mode 0700. It holds both scratch
harness homes, the harness working directories, the broker root and all raw logs. It survives
reboots and is the same in every agent session, so one login and one log serve the whole slice.
Section 7 says what happens to it afterwards.

**Socket layout (DEC-001).** The broker owns a root directory, `$POSTAL_PROBE_ROOT` (default:
`$SCRATCH/run`). Each probe launch gets its own directory holding exactly
one socket:

```
$POSTAL_PROBE_ROOT/
  broker.log.jsonl          # every wire line and broker event, timestamped
  <launch>/probe.sock       # e.g. claude-inbox-1/probe.sock; dir mode 0700
```

The launch directory is the identity. Whoever connects to `claude-inbox-1/probe.sock` *is* that
launch, and nothing in a message names it. On the host an adapter finds its socket through
`POSTAL_PROBE_SOCKET`, which the probe's launch command sets. Inside `jpi` the launch directory is
bound read-only at `/run/postal`, so the socket is always `/run/postal/probe.sock` (section 5).

**Wire format.** Newline-delimited JSON, one object per line, with a `type` field. A launch may
have several connections at once, for example a hook process and an MCP server.

| direction | `type` | fields | meaning |
|---|---|---|---|
| adapter → broker | `hello` | `harness`, `role`, `pid`, `session?` | introduces a connection; `session` is the harness's conversation id when known |
| adapter → broker | `event` | `name`, `session?`, `turn?`, `data` | a harness event, logged verbatim (hook stdin JSON, pi event payload) |
| adapter → broker | `result` | `wake_id`, `ok`, `detail` | what the adapter did with a wake |
| broker → adapter | `wake` | `wake_id`, `body` | deliver this text as mail, by the mechanism under test |

`role` says what a connection is for:

- `mcp`, `extension` and `hook-wake` can receive wakes. `hook-wake` is a hook process that waits for a wake: the Claude `asyncRewake` hook, or the blocking `Stop` fallback.
- `hook` is event-only. It never receives a wake.

`harness` is `host` only for the control runs of `reach.ts` (section 6), which no harness starts.

```ts
// spikes/wire.ts — the whole shared surface
export type Role = "mcp" | "extension" | "hook-wake" | "hook";
export type Hello = { type: "hello"; harness: "claude" | "codex" | "pi" | "host"; role: Role; pid: number; session?: string };
export type Event = { type: "event"; name: string; session?: string; turn?: string; data: unknown };
export type Result = { type: "result"; wake_id: string; ok: boolean; detail: string };
export type Wake = { type: "wake"; wake_id: string; body: string };
export type Line = Hello | Event | Result | Wake;
export function connect(path: string, onLine: (l: Line) => void): { send(l: Line): void; close(): void };
export function lines(stream: NodeJS.ReadableStream, onLine: (l: Line) => void): void; // split + JSON.parse
```

**Broker** (`spikes/broker.ts`). One process. The operator drives it with commands on stdin and
so controls timing by hand.

- `open <launch>`: create `<launch>/probe.sock`. Print `opened <launch>` only once the socket
  is listening. A name that is already open is refused.
- `wake <launch> <role> <text>`: the operator names the receiver. The broker sends the wake to
  the newest live connection on that launch that said `hello` with that role, and to no other.
  The broker refuses `hook` as a target. If no connection matches, it logs `dispatch_failed`
  and prints the reason. It does not fall back to another role.
- `close <launch>`: first retire the launch from routing. Then stop listening, destroy every
  connection it accepted, and remove the directory. Only after that can the name be opened
  again. Node's `server.close()` alone leaves accepted connections able to send data, which was
  reproduced on host Node 26.
- `ls`: list open launches and their live connections by role.

**Markers.** Every wake body begins with a unique marker, `[postal:<wake_id>]`, where
`wake_id` is the broker's own id. The marker is how the operator matches a wake to the harness
transcript.

**What each record proves.**
- `result.ok` records only what the adapter did: it posted, notified, queued, or failed.
- Whether the intended turn started is shown by the harness transcript, or by a harness event,
  containing the marker.
- An EVD claims a wake works only when it has that second piece of evidence.

**Log.** `broker.log.jsonl` has one record per line:
`{ts, launch, conn, dir: "in"|"out"|"broker", line}`.
- `in` and `out` lines are wire messages.
- `broker` lines are lifecycle events: `opened`, `connected`, `hello`, `disconnected`,
  `dispatch_failed` (with a reason), `closed`.

This log, together with each harness's transcript, is the raw evidence. The EVD
records quote reviewed excerpts from it (section 7).

```mermaid
sequenceDiagram
  participant Op as operator
  participant B as broker
  participant A as adapter (wake-capable role)
  participant H as harness (idle)
  Op->>B: open claude-inbox-1
  B-->>Op: opened claude-inbox-1
  A->>B: hello {harness, role: mcp, pid, session}
  Op->>B: wake claude-inbox-1 mcp "ping"
  B->>A: wake {wake_id, body: "[postal:<wake_id>] ping"}
  A->>H: mechanism under test
  A->>B: result {wake_id, ok, detail}
  H-->>A: hooks/events fire (turn start, end, interrupt)
  A->>B: event {name, session, turn, data}
  Note over Op,H: turn started = marker seen in transcript or event
```

This sequence holds for every broker-driven wake probe. Only the "mechanism under test" step
changes. The Codex host-shell baseline and the reachability checks follow their own steps
(sections 4 and 6).

**Verification.** `spikes/wire.test.ts`, run with `node --test`, covers:

- framing: lines split across chunks, a partial final line, and a malformed line that is
  logged and skipped;
- routing: open a launch and connect two adapters, one `mcp` and one event-only `hook`. A `wake
  … mcp` reaches only the `mcp` connection. With the `mcp` connection gone, the same wake logs
  `dispatch_failed`, and the `hook` connection receives nothing;
- lifecycle: `opened` is printed only after `listen`. After `close`, a previously accepted
  connection is destroyed, any further data from it is not logged, and the name can be
  reopened.

The probes themselves check everything else.

<!-- doctrine:section sec-3 -->
## 3. Claude probe (host)

**Setup.** A scratch config directory, `CLAUDE_CONFIG_DIR=$SCRATCH/claude-home`, logged in once
to the personal account by the user with `/login` (inq-7). The user's real `~/.claude` stays
untouched. It is kept in reserve in case the scratch setup itself skews a result.

**Path rule** (applies to every fixture, Claude and Codex). Fixture commands never depend on the
working directory a harness starts in. Every script path is absolute, under `$POSTAL_REPO`, the
postal checkout. Claude's MCP config uses `${POSTAL_REPO}` expansion. Hook commands run through a
shell, which expands the variable. Harnesses start in a scratch working directory.

```sh
POSTAL_REPO=$HOME/dev/postal \
POSTAL_PROBE_SOCKET=$POSTAL_PROBE_ROOT/<launch>/probe.sock \
POSTAL_PROBE_STATE=$POSTAL_PROBE_ROOT/<launch> \
CLAUDE_CONFIG_DIR=$SCRATCH/claude-home \
[POSTAL_STUB_MODE=<inbox|channel>] \
claude --strict-mcp-config \
       --settings $POSTAL_REPO/spikes/claude/settings-<variant>.json \
       [--mcp-config $POSTAL_REPO/spikes/claude/mcp.json] \
       [--dangerously-load-development-channels server:postal]
```

The bracketed parts depend on the variant. Variants (a) and (c) set `POSTAL_STUB_MODE` and pass
`--mcp-config`. Only (c) passes the channel flag. Variants (b) and (d) omit all three, so no stub
runs. `mcp.json` hands `POSTAL_STUB_MODE` and `POSTAL_PROBE_SOCKET` to the stub by `${VAR}`
expansion in its `env`. Hooks inherit Claude's environment.

**Components.**

- `spikes/claude/stub.ts`: a stdio MCP server named `postal`. It answers `initialize`,
  `notifications/initialized` and `tools/list` (no tools). `POSTAL_STUB_MODE` selects its wake
  action. It says `hello` with role `mcp`; it does not know the session id, which the hooks
  report.
  - `inbox`: open `CLAUDE_CODE_MESSAGING_SOCKET`, then write two lines (CL5a):
    `{"type":"auth","token":$CLAUDE_CODE_MESSAGING_TOKEN}` (only if the token is set), and
    `{"type":"user","message":{"role":"user","content":<body>}}`. Then close. The variable
    reaches MCP children (CL5b). If it is missing, the stub fails the wake with that reason. It
    does not guess the path.
  - `channel`: declare `capabilities.experimental['claude/channel'] = {}` at `initialize`. On a
    wake, write the notification
    `{"jsonrpc":"2.0","method":"notifications/claude/channel","params":{"content":<body>,"meta":{"wake_id":<id>}}}`
    to stdout (CL1).
- `spikes/hook.ts`: one hook script, shared with Codex (section 4). It reads the hook's stdin
  JSON, connects, and sends `event {name: hook_event_name, session: session_id, turn, data}`.
  On `SessionStart` only, it also writes `session_id` to `$POSTAL_PROBE_STATE/session`. Its mode
  comes from its arguments:
  - `log`: role `hook`; send the event and exit 0.
  - `rewake`: role `hook-wake`. After `hello`, send `event armed {by: hook_event_name, pid}`,
    then wait. On the first wake, print the body to stderr, send `result`, and exit 2; a waiter
    takes at most one wake. At its own deadline, slightly under the hook `timeout`, exit 0.
  - `stop-block`: if `stop_hook_active` is true, exit 0 at once, so it never blocks a turn it
    has already continued. Otherwise use role `hook-wake`, send `armed`, and wait. On a wake,
    print `{"decision":"block","reason":<body>}` and exit 0. At its deadline, exit 0 without
    blocking.

**Settings** (`spikes/claude/settings-<variant>.json`). Every variant logs `SessionStart`,
`UserPromptSubmit`, `Stop`, `Interrupt` and `SessionEnd` through `hook.ts log`. Variants differ
only in their wake hooks:

| variant | MCP mode | wake hook | notes |
|---|---|---|---|
| (a) inbox | `inbox` | none | |
| (b) asyncRewake | none (stub absent) | `hook.ts rewake` on `Stop` only, `"asyncRewake": true`, `"timeout": 3600` | Each `Stop` arms exactly one waiter, so every wake has one candidate receiver. Record whether 3600 is accepted. |
| (c) channel | `channel` | none | The operator accepts the startup confirmation by hand. Record its text. |
| (d) Stop block | none | `hook.ts stop-block` on `Stop`, `"timeout": 120` | Only if (a)–(c) all fail. It has its own procedure, below. |

**Runs for (a)–(c).**

1. **Idle wake.** Finish one turn by hand and leave the session idle. For (b), first check in
   the log that the `armed` event came from that turn's `Stop`. Then send
   `wake <launch> <role> "…"`. The wake works if a new turn starts whose input contains the
   marker. Record how the message shows in the transcript (user turn, channel tag, or system
   reminder), the delay, and which hooks fired.
2. **Busy wake.** Start a turn that runs the long command, `timeout 60 tail -f /dev/null`, in the
   foreground via Bash. Claude's Bash tool refuses a foreground `sleep`. Check that the command is
   running, then send the wake. Does the message arrive between tool calls, on the next turn, or not at all? Does
   anything interrupt?
3. **Repeat.** A second idle wake in the same session shows the mechanism re-arms. For (b), the
   receiver must be the waiter armed by the latest `Stop`, matched by pid in the `armed` event.
   No other waiter may still be alive.

**Procedure for (d), the blocking `Stop` hook.** The waiter exists only while the current turn's
`Stop` hook runs. So the order differs from the other variants:

1. Inside a zmx session, with zmux's Claude state hooks added to the settings, send a prompt by
   hand and let the turn end.
2. Wait for the `hook-wake` `hello` and the `armed` event from `Stop`. While the hook is
   pending, read zmx `state` (CON-001: does it read as idle, working or blocked?).
3. Send the wake. Record whether the original turn continues with the marker as its reason,
   and the `stop_hook_active` value on the next `Stop`.
4. A separate no-wake trial: let the hook reach its 120 s deadline. Record what Claude shows,
   and `state` before and after.

**Expected but unproven.** CL5a (the inbox format) comes from the binary, not the docs. Run 1 of
(a) is what proves the MCP child can deliver it and that an idle Claude starts a turn with the
marker. Own-child delivery should need no `crossSessionInbound` setting (CL5). If Claude holds or
refuses the message, that is a result to record. Do not change the setting to make it pass.

<!-- doctrine:section sec-4 -->
## 4. Codex probe (host)

**Setup.** A scratch `CODEX_HOME=$SCRATCH/codex-home`, logged in once by the user
(`codex login`). Its `config.toml` is written when the scratch home is created, with absolute
paths, because the section 3 path rule applies here too. It is written before the login, and sets:

- `cli_auth_credentials_store = "file"`, so the login is stored in the scratch `CODEX_HOME` and
  never in the OS keyring;
- the `postal` MCP server: `command = "node"`, `args = ["<repo>/spikes/codex/stub.ts"]`.
  - `env` sets `CODEX_HOME` to the scratch home, so the queue sender's home is fixed.
  - `env_vars = ["POSTAL_PROBE_SOCKET", "POSTAL_PROBE_STATE"]` forwards the two per-launch values
    from the TUI's environment. Codex gives an MCP child only a short fixed list of variables plus
    the ones named here. One config then serves every launch;
- inline `[hooks]` for `SessionStart`, `UserPromptSubmit`, `Stop`, `Interrupt` and `SessionEnd`,
  each running `node <repo>/spikes/hook.ts log --harness codex`. Codex may first ask to trust
  the hooks. Record what it asks, and approve by hand.

The TUI runs as zmux launches it, with the default sandbox (`workspace-write`), from
`$SCRATCH/clean`, which is its own git repository. Elsewhere under `$HOME`, itself a git repository,
Codex reads the real `~/.codex/config.toml` as project config. This happened in codex-1 and codex-3:

```sh
POSTAL_PROBE_SOCKET=$POSTAL_PROBE_ROOT/<launch>/probe.sock \
POSTAL_PROBE_STATE=$POSTAL_PROBE_ROOT/<launch> \
CODEX_HOME=$SCRATCH/codex-home \
codex --no-daemon
```

The hooks take both `POSTAL_` values from the TUI's environment. Before the first run, check that
the broker log shows a `hello` from the stub and one from a hook on this launch's socket.

**Thread id.** Pinned Codex source types `SessionStart.session_id` as the thread id
(`ThreadId`). `hook.ts` writes it to `$POSTAL_PROBE_STATE/session` on `SessionStart` only. In
the pinned source that hook runs when a thread's next turn starts, not when the thread opens. So
finish one turn by hand before the first wake, and again after any switch. The first enqueue must also show that the id targets the thread loaded in this TUI: the
marker-bearing turn must appear there.

**Component.** `spikes/codex/stub.ts` is a stdio MCP server with no tools. It says `hello` with
role `mcp`. On a wake it reads the thread id from the state file. It sends `event queue_invoked`
with a timestamp, then runs `codex queue --thread <id> --message <body>`. When the command exits,
it sends `result` with the exit code, stderr and the completion time. The child runs outside
the shell sandbox, because MCP servers do (CX10).

**Timing.** Measure from queue invocation to the start of the marker-bearing turn: the
`UserPromptSubmit` event or the transcript entry carrying the marker, whichever the harness
gives. Record command completion separately. Use the same endpoints for both sender paths. For
the host-shell baseline the operator logs the invocation time
(`date +%s.%N; codex queue …`). The watcher polls every 10 s (CX2), so a turn is expected within
about 10 s. A wake counts as failed only after a 60 s observation window, six watcher ticks.

**Runs (inq-4).**

| run | daemon | how the message is queued | what to record |
|---|---|---|---|
| primary | none running (`app-server-control.sock` absent) | stub, `wake … mcp` | Does the idle, loaded thread start a turn with the marker? Latency and completion, as above. |
| baseline | none | operator, host shell: `CODEX_HOME=… codex queue --thread <id> --message "[postal:manual-1] …"` | same as primary; shows whether the MCP child adds anything |
| (i) | `codex app-server daemon start` on the same `CODEX_HOME` | stub, no `--resume` | Does the message go through the daemon and still wake the `--no-daemon` TUI? |
| (ii) | none | operator, host shell, `--resume` | The warning text; whether anything changes (expect nothing, CX4) |
| interrupted | none | stub, after Esc on a running turn | Does an `Interrupted` thread wake within the window (CX3 predicts no)? |
| busy | none | stub, during the long command (section 3) | Queued until idle, or dropped? |

`--resume` never runs while a daemon is running (inq-4). It could load the thread a second time
and hide a failure (brief Q23).

<!-- doctrine:section sec-5 -->
## 5. pi probe (jpi)

**Postal flake** (inq-5). Postal's `flake.nix` already exposes `packages.<system>.dev-tools`, from the
dev-envs template, and its `nixpkgs` already matches the dev-envs pin. For the pi trials, set two
keys in its `passthru.devEnv`:

```nix
passthru.devEnv = {
  mounts = [ { from = "$POSTAL_PROBE_SOCKDIR"; to = "/run/postal"; mode = "ro"; } ];
  hostEnv = [ "POSTAL_PI_DELIVER" ];
};
```

- dev-envs adds a project's `devEnv.mounts` to `jailed-pi`'s `extraOptions`
  (`~/flakes/dev-envs/flake.nix:136-148`). `$VAR` sources are expanded on the host when the
  jail starts (`~/flakes/dev-envs/dev-env.nix:115`).
- The jail starts with a cleared environment. `hostEnv` forwards the named host variables
  (`dev-envs/flake.nix:93`), which is how `POSTAL_PI_DELIVER` reaches pi.
- **The edit is temporary and is never committed.** dev-envs adds the mount to every postal jail
  (`jpi`, `jcl`, `jcx`, `jsh`), and `bwrap` refuses an empty source path. While the mount is there,
  no postal jail starts unless `POSTAL_PROBE_SOCKDIR` is set. Make the edit just before the pi
  trials. Revert it after the last `jpi` check (section 6, check 1).
- A read-only bind of the socket's *directory* follows `launch-relay.nix` and the satan-mcp
  binds.

**Launch order.** The mount is resolved once, at jail start, so the order is fixed:

1. broker: `open pi-1`, and wait for `opened pi-1`;
2. `export POSTAL_PROBE_SOCKDIR=$POSTAL_PROBE_ROOT/pi-1 POSTAL_PI_DELIVER=<followUp|steer>`;
3. start `jpi` in postal's root, loading the extension:
   `jpi -e /workspace/postal/spikes/pi/postal-probe.ts`. The launch directory is bound at
   `/workspace/postal`, and `jpi` passes its arguments to pi (`dev-envs/flake.nix:287-292`).

If the variable is unset or the directory is missing, the launch is not usable. Record what
the jail does, and relaunch.

**Extension** (`spikes/pi/postal-probe.ts`). It follows pi's lifecycle rules (PI4): it opens
nothing in the factory.

- `session_start`: connect to `/run/postal/probe.sock` (`POSTAL_PROBE_SOCKET` overrides this for
  host testing). Send `hello {harness: "pi", role: "extension", pid, session:
  ctx.sessionManager.getSessionId()}`. Then send `event config {deliverAs}` with the mode it
  resolved (from `POSTAL_PI_DELIVER`, default `followUp`), and `event session_start {reason,
  previousSessionFile}`.
- `before_agent_start`: forward `messageType` and, for `custom`, the starting message, which
  should hold the marker.
- `context`: fired before each model call. Forward a per-run request counter and whether any
  message holds an undelivered marker.
- `agent_start`, `turn_end`, `agent_settled` (with `aborted`): forward as events, with the
  session id.
- `session_shutdown`: send the event (with `reason`), then close the connection. The handler is
  idempotent.
- On `wake`: call `pi.sendMessage({customType: "postal", content: body, display: true},
  {triggerTurn: true, deliverAs})`. Send `result` with `ctx.isIdle()` at receipt.

**Runs.**

1. **Idle wake.** It works if `before_agent_start` arrives with `messageType: "custom"` and the
   marker in the starting message, followed by `agent_start`. `agent_settled` should end it.
2. **Busy wake**, once with `followUp` and once with `steer`. The workload must leave another
   tool step pending when the wake arrives: a prompt asking for `sleep 30`, then a second
   command, with the wake sent during the sleep. Record which model request, by `context`
   counter, first holds the marker. Is the running turn affected? `steer` should deliver before
   the next model call, and `followUp` only when no tool calls remain (PI1).
3. **Session switch.** `/new`, then `/resume` of the first session. The old instance should
   send `session_shutdown` and close. The new instance should reconnect with a new `hello`
   carrying the new session id and `session_start.reason`. The socket, and so the launch
   identity, stays the same (DEC-001). A wake after the switch should still work.
4. **Esc.** Does `agent_settled` arrive with `aborted: true`, and does `turn_end` fire? This
   feeds section 6.

<!-- doctrine:section sec-6 -->
## 6. Cross-harness observations and reachability

Many results here could be negative: an event that never fires, or a connection that fails. A
negative counts only when a positive control shows the check itself worked, and when the
observation window is stated.

### Boundary observations

Each harness gets a dedicated session for these, separate from the wake runs. The evidence is the
`event` lines that sections 3–5 already log, compared with an independent record: the harness's
own transcript or session file.

**Conversation switch.** Note the session id in the transcript before and after the switch, then
compare it with what the events report. After each switch, send nothing for 30 s, then submit a
prompt. Record whether the event arrived at the switch or only with that next turn. Codex source
predicts the next turn (section 4). Only silence through both steps counts as "not reported".

| harness | action | events to compare |
|---|---|---|
| Claude, variant (a) setup | `/clear`, then `/resume` of the first session | `SessionEnd.reason`; `SessionStart.source` and `session_id` |
| Codex, primary setup | start a new thread in the TUI, then resume the first | `SessionStart.source` and `session_id` |
| pi, `jpi` setup | `/new`, `/resume`, `/fork` | `session_shutdown.reason`; the new `hello.session`; `session_start.reason` |

**End-event identity.** Take the expected session (and turn, where the harness has one) from the
turn's start event and from the transcript. Then compare the end event with it: `Stop.session_id`
for Claude, `Stop.session_id` and `turn_id` for Codex, and for pi the session of the connection
that sent `agent_settled`. Do this once in a fresh session and once after a switch, where a stale
id would show.

**Interrupt.** Press Esc in each of these scenarios. The first and third are the cases behind
CON-001.

| scenario | Claude | Codex | pi |
|---|---|---|---|
| during a streamed response | yes | yes | yes |
| during a tool call (the long command, section 3) | yes | yes | yes |
| on an approval dialog | yes | yes | only if pi shows one |

For each scenario:

1. Confirm from the transcript or screen that the response, command or dialog was active, and
   that Esc ended it.
2. Watch for 90 s. zmux EVD-014 saw nothing for 70 s.
3. Record whether the interrupt event fired (`Interrupt`, or `agent_settled.aborted`), the ids it
   carried, and whether a normal end event (`Stop`, `turn_end`) fired too.
4. Control: finish a normal turn in the same session and check that its end event is logged. If
   it isn't, the logging path is broken and the negative does not count.

### Reachability checks

`spikes/reach.ts <socket> <harness>` makes one bounded connection attempt. It prints `started`
first, so a command that never ran is visible. On connecting, it sends a `hello` with role `hook`
and the given harness: `host` for a control run, `pi` or `codex` for a check. The broker log then
tells them apart.

| exit | meaning |
|---|---|
| 0 | connected, `hello` sent |
| 10 | connection error; prints the code (`EPERM`, `ENOENT`, `EACCES`, …) |
| 11 | no result within 5 s |

Run it from the host against the same socket immediately before and after each check. Both must
exit 0 and appear in the broker log. Otherwise the check is void.

1. **From inside `jpi`.** The extension's connection shows that the pi process can reach the
   socket. Running `reach.ts /run/postal/probe.sock pi` from pi's shell tool shows that an ordinary
   in-jail process can too.
2. **From Codex's shell sandbox.** Ask Codex, under `workspace-write`, to run
   `reach.ts <path> codex` with the launch socket's absolute host path, which is outside the
   workspace. Record the effective
   sandbox mode and network policy. Source predicts exit 10 with `EPERM` (CX9). The MCP stub's
   connection in the same session is the contrast (CX10).

For check 2, these are different outcomes and are recorded as such: Codex declined to run the
command; the command was run outside the sandbox after an approval; the command failed before
`started`; the connection returned an error.

<!-- doctrine:section sec-7 -->
## 7. Evidence records

There is one EVD per result that can be cited on its own (inq-8). Each is created with
`doctrine knowledge` as kind `evidence`, provenance `experiment`.

| # | EVD subject | from | answers (CHR-001) |
|---|---|---|---|
| 1 | Claude idle wake: inbox socket, own-child post | §3 (a) | Claude idle wake; busy behaviour |
| 2 | Claude idle wake: `asyncRewake` hook | §3 (b) | same |
| 3 | Claude idle wake: development channel | §3 (c) | same; RV-001 F-9 gate |
| 4 | Claude turn continuation: blocking `Stop` hook | §3 (d) | the `Stop` fallback; hook timeout; zmx `state` effect. Only if run; otherwise not created |
| 5 | Codex idle wake: `codex queue` under `--no-daemon` | §4, all runs | Codex idle wake; which process, which `CODEX_HOME`, from where |
| 6 | pi idle wake: `sendMessage` with `triggerTurn` under `jpi` | §5 runs 1–2 | pi idle wake; steer vs follow-up |
| 7 | Claude boundary events | §6 | conversation switch; end-hook identity; Esc |
| 8 | Codex boundary events | §6 | same |
| 9 | pi boundary events, including reconnect across a switch | §5 run 3–4, §6 | same |
| 10 | Socket reachability from inside `jpi` | §6 check 1 | jail reaches the endpoint |
| 11 | Socket reachability from Codex's shell sandbox | §6 check 2 | sandbox reaches the endpoint |

**Every EVD states:**

- the harness version, flags, config home (real or scratch) and account;
- the confinement: host, `jpi`, or the Codex sandbox mode;
- the method: the commands and the run sequence;
- what was observed: reviewed excerpts of the broker log and the transcript;
- a verdict (works, does not work, or gated) and the reason.

**Verdict criteria.**

- **Idle wake (rows 1–3, 5, 6):** "works" needs the marker in a *new* turn, started while the
  session was idle (section 2). `result.ok` alone does not count.
- **Turn continuation (row 4):** "continues" needs the *original* turn to carry on with the marker
  as its reason. The session was never idle, so this is not an idle wake. The F-9 summary reports
  it separately. If rows 1–3 fail and row 4 continues, Claude still has no idle wake, and the F-9
  decision is still due, with row 4 as one option.
- **Boundary and reachability (rows 7–11):** a negative needs its positive control and its
  observation window (section 6).

**What gets committed.** Raw broker logs, transcripts and command output stay in `$SCRATCH`.
They hold verbatim hook payloads and conversation text, so they may contain paths, prompts or
credentials that the stubs never chose to send. Each EVD quotes only the excerpts its verdict
needs: the marker or correlation id, the order of events, and the timings. Every excerpt is read
for private content before it is committed.

**Afterwards.** CHR-001 is closed once every row has an EVD or a stated reason for its absence. Then
log out of both scratch homes (`/logout` in Claude, `codex logout` in Codex, each with its scratch
home set). `$SCRATCH` itself is kept for the adapter design, by the user's decision of 2026-12-15.

<!-- doctrine:section sec-8 -->
## 8. Code impact and verification

All code is throwaway probe code under `spikes/`, plus a temporary edit to the postal flake. No production path
changes.

| path | change |
|---|---|
| `flake.nix` | temporary, never committed: `devEnv.mounts` and `devEnv.hostEnv` for the pi trials (§5) |
| `spikes/wire.ts` | new: line types, `connect`, `lines` (§2) |
| `spikes/wire.test.ts` | new: framing, routing and lifecycle tests (§2) |
| `spikes/broker.ts` | new: stdin-driven broker, per-launch sockets, `broker.log.jsonl` (§2) |
| `spikes/hook.ts` | new: `log`, `rewake` and `stop-block` modes, shared by Claude and Codex (§3, §4) |
| `spikes/claude/stub.ts` | new: MCP stub, `inbox` and `channel` modes (§3) |
| `spikes/claude/mcp.json`, `spikes/claude/settings-{inbox,rewake,channel,stop-block}.json` | new: fixtures with `${POSTAL_REPO}` paths (§3) |
| `spikes/codex/stub.ts` | new: MCP stub that runs `codex queue` (§4) |
| `spikes/codex/mkhome.sh` | new: creates the scratch `CODEX_HOME` and writes `config.toml` with absolute paths (§4) |
| `spikes/pi/postal-probe.ts` | new: the pi extension (§5) |
| `spikes/reach.ts` | new: bounded connection check with distinct exit statuses (§6) |
| `spikes/reach.test.ts` | new: tests for the `reach.ts` exit statuses (§6) |
| `spikes/mcp.ts` | new: the MCP server code both stubs share (§3, §4) |
| `spikes/trial.sh` | new: starts a Codex or Claude trial with its whole environment (§3, §4) |
| `spikes/README.md` | new: launch commands, run order for each probe, and the cleanup (§7) |
| `.doctrine/knowledge/evidence/` | new: the EVD records, with reviewed excerpts (§7) |

Design-target selectors: `spikes/**`, `.doctrine/knowledge/evidence/**`. `flake.nix` is left out
because its edit is never committed.

**Verification.**

- `node --test spikes/` passes. It runs the wire, routing and lifecycle tests in §2.
- While the flake edit is in place, `nix eval .#dev-tools.passthru.devEnv` shows the mount and the
  forwarded variable. After the pi trials, `git diff flake.nix` is empty and `jsh` starts.
- Node's type stripping does not type-check. A `tsc --noEmit` run is optional, because the code
  is throwaway, and the repo has no linter yet.
- The probes are the real verification. The slice is done when every EVD in §7 exists with a
  clear verdict, or its absence is explained, and CHR-001's questions are answered or marked
  unanswerable on this host.

<!-- doctrine:section sec-9 -->
## 9. Assumptions, risks and what the results feed

**Assumptions** that the probes test rather than trust:

- The research findings, which come from source and docs (research.md), hold at runtime on this
  host.
- The inbox line format in CL5a is a candidate recovered from the 2.1.346 binary. It is not
  documented, and nothing has been delivered with it yet.
- `SessionStart.session_id` is the Codex thread id that `codex queue --thread` accepts. Pinned
  source types it as `ThreadId`.
- `devEnv.mounts` and `devEnv.hostEnv` take effect for `jailed-pi` launched from postal's root.
- Scratch logins do not disturb the real ones. For Codex, §4 selects the file store inside the
  scratch `CODEX_HOME`. For Claude, the login is assumed to stay inside `CLAUDE_CONFIG_DIR`.
  Check after `/login` that the credentials file is there and the real one is unchanged.

**Risks.**

- The Claude inbox socket is an internal interface. It may change without
  notice. If postal adopts it, it needs a version pin and a check at startup.
- The development channel flag asks for confirmation at every launch. Even if it works, it may
  be unusable unattended.
- Codex may ask to trust hooks, and the queue has 10 s polling latency. Both affect postal's
  wake latency and setup.
- `asyncRewake` keeps its `timeout`. If Claude caps the value, a long idle period needs re-arming
  by something other than `Stop`.
- Probes use real quota. Raw logs may hold private content; §7 keeps them out of git.
- `$SCRATCH` holds live credentials in plain files until the §7 cleanup.

**What the results feed.**

- CHR-002, the v0.1 rescope, picks each harness's wake path from §7 rows 1–6.
- The RV-001 F-9 release gate: if (a)–(c) all fail for Claude, the CHR-001 fallback decision
  (host-only PTY wake, or a relaxed gate) is due, whatever (d) shows.
- CON-001: each interrupt result supports only the harness, version and scenario observed. The
  results may justify proposing a narrower constraint for those cases. Any scenario not run stays
  under CON-001 as written. The user agreed to the revision on 2026-12-15, and it was made within this slice.
- DEC-001: rows 7–9 show whether each harness reports a conversation switch with the new id, and
  when. If the report comes only with the next turn, conversation claims are stale until then. Row
  9 shows the socket identity surviving pi's extension reloads.

No blocking question remains open.

