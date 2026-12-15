<!-- doctrine:section sec-1 -->
## 1. What this slice does, and where it stops

The v0.1 brief assumes that Claude Code, Codex and pi behave in certain ways: a wake starts a turn, a conversation switch is
reported, an adapter can tell the main session from background work. The harness wake spikes (SL-001) showed some of this, for
Claude and Codex only outside a jail. This slice tests the rest inside the real jails (`jcl` for Claude, `jcx` for Codex, `jpi`
for pi), so that the broker is not built on a guess.

The output is a table, `docs/harness-capabilities.md`, with a verdict for each capability and harness. Each verdict cites
evidence records (EVDs).

**In the slice:** small extensions to the SL-001 probes in `spikes/`; trials that an agent drives; a socket isolation check; the
table and its evidence; answers to the step 2 questions in `docs/brief-v0.1.md` §10.

**Not in the slice:** the real broker, protocol, adapters and CLI; any change under `~/flakes`; pox; launches started by an
agent; how a retired launch is detected.

```mermaid
flowchart LR
  agent([driving agent<br/>on the host]) -- "open / wake / notice" --> broker[stub broker<br/>host process]
  agent -- "keys and screen, through zmx" --> jail
  broker --- dirA[("$ROOT/&lt;launch&gt;/<br/>probe.sock")]
  broker --- dirB[("other launch,<br/>human, admin")]
  subgraph jail [jcl, jcx or jpi]
    h[harness] --- ad[adapter<br/>MCP server or extension]
    h --- hk[hook.ts]
    h --- sh[agent's shell] -.-> nested[nested harness]
  end
  dirA == "bound read-only at /run/postal" ==> jail
  dirB -. "must not be reachable" .-x jail
```

This shows what each party can reach. A jail gets one launch directory. The nested harness must not connect, even though it
runs in the same jail (§4).

**Governing records.** ADR-001 (a jail gets its own launch's socket and nothing else), ADR-002 (TypeScript adapters), DEC-001
(the socket is the identity), CON-001 (end events are not guaranteed). Three decisions are on trial here: DEC-002 (when a notice
counts), DEC-003 (blank `POSTAL_SOCKET` in the agent's shell) and DEC-004 (the conversation ID travels on messages). POL-001 (the
check gate) does not cover `spikes/`.

<!-- doctrine:section sec-2 -->
## 2. Where the trials run

**Homes.** Claude and Codex use the scratch homes from SL-001, `claude-home` and `codex-home` in `$SCRATCH`
(`~/.local/state/postal-spikes`). `CLAUDE_CONFIG_DIR` and `CODEX_HOME` select them. The user logs in to each once on the host
before the trials, and logs out after. pi has no scratch home: it runs with the jail's own pi configuration and leaves its
session files there, as in SL-001. It starts with `-ne -e <probe>`, so that only the probe extension loads. The jail's other pi
extensions include ones that change the model's context.

**Scratch Codex configuration.** `mkhome.sh` writes it, and refuses to replace an existing file. Move the SL-001 `config.toml` aside
first, then run the script again. Codex then asks again for trust in the folder and the hooks.

**Start folder.** Every session starts in `$SCRATCH/clean`, an empty git repository, which the jail binds at `/workspace/clean`.
`jcl` skips permission prompts, so it must not start in a repository that matters.

**Jail access.** One temporary edit to postal's `flake.nix`, never committed:

```nix
passthru.devEnv = {
  env = {};
  hostEnv = ["POSTAL_SOCKET" "POSTAL_REPO" "POSTAL_STUB_MODE" "CLAUDE_CONFIG_DIR" "CODEX_HOME"];
  mounts = [
    { from = "$POSTAL_PROBE_SOCKDIR"; to = "/run/postal"; mode = "ro"; }
    { from = "$HOME/dev/postal/spikes"; to = "~/dev/postal/spikes"; mode = "ro"; }
    { from = "$HOME/.local/state/postal-spikes/claude-home"; to = "~/.local/state/postal-spikes/claude-home"; mode = "rw"; }
    { from = "$HOME/.local/state/postal-spikes/codex-home"; to = "~/.local/state/postal-spikes/codex-home"; mode = "rw"; }
  ];
};
```

- The launch directory is mounted, not the socket, so a socket created later still appears in the jail.
- The probes and homes keep their host paths, because the scratch Codex configuration names absolute paths. `$SCRATCH` itself is
  not mounted, so `$SCRATCH/run`, with every launch's socket, stays out of the jail.
- While the edit is in place, a postal jail does not start unless `POSTAL_PROBE_SOCKDIR` is set and every source exists.
- The two mount points under `~` leave empty folders in the jails' shared home. Cleanup removes them (§6).

**Starting a session.** `trial.sh <claude|codex|pi> <launch> [--host]` sets the whole environment and starts the harness. The
driving agent runs it inside a new zmx session with a clean environment (`env -i`), because its own shell holds live Claude and
hcom variables. In a zmx session `jcl`, `jcx` and `jpi` run directly instead of opening another session.

In a jail, `trial.sh` starts Codex with `sandbox_mode = "danger-full-access"` and `approval_policy = "never"`, as the user's own
jailed Codex runs: the jail is the sandbox. With `--host` it leaves both at their defaults.

`trial.sh <harness> --nested` is for the nested-session trial (§4). It runs the bare harness once, without another jail,
with the same probe flags and in the current folder. It leaves `POSTAL_SOCKET` as it finds it.

| variable | in a jail | with `--host` |
|---|---|---|
| `POSTAL_SOCKET` | `/run/postal/probe.sock` | `$ROOT/<launch>/probe.sock` |
| `POSTAL_PROBE_SOCKDIR` | `$ROOT/<launch>`, read by the launcher only | not set |
| `POSTAL_REPO` | `~/dev/postal` | the same |

`$ROOT` is `$SCRATCH/run`. `trial.sh` creates the launch directory if it is missing, so that a jail can start before the broker.

**Models.** The cheapest, at the lowest effort: Haiku at `low`, `gpt-6-luna` at `low`, and for pi the cheap gateway model at its
lowest thinking level. A trial that fails because the model did not follow an instruction is repeated with a clearer instruction.
It is not a harness result.

<!-- doctrine:section sec-3 -->
## 3. What the probes gain

The SL-001 design (`.doctrine/slice/001/design.md` §2) describes the stub broker and its line format. This section gives only
the changes. `POSTAL_PROBE_SOCKET` becomes `POSTAL_SOCKET`, the real name. `POSTAL_PROBE_STATE` and the session file go away.

### Line format

```ts
export type Hello = {
  type: "hello"; harness: Harness; role: Role; pid: number; session?: string;
  instance: string; // random, one per adapter instance; unchanged by a reconnect
  started: string;  // when the adapter's process started, ISO 8601
};
export type Event = { type: "event"; name: string; session?: string; turn?: string; main?: boolean; data: unknown };
export type Wake = { type: "wake"; wake_id: string; body: string; session?: string };
export type Ask = { type: "ask" };                                  // a turn is starting: is there mail?
export type Notice = { type: "notice"; wake_id?: string; body?: string; stall?: "before" | "after" }; // no wake_id: no mail
```

A process ID is not enough to recognise an adapter: jails have their own process IDs, and one pi process holds several extension
instances in turn.

### Broker

| change | behaviour |
|---|---|
| Restart | Stopping the broker closes its sockets and leaves the launch directories. `open` accepts an existing directory and replaces a leftover socket file. `close` still removes the directory. |
| Current conversation | The broker keeps the session of the latest event marked `main`, and puts it in the next wake. It is held in memory, so after a restart a wake has none until the next such event. |
| Target | `wake <launch> <role\|#conn> <text>`. `#conn` picks one connection by its number from `ls`. |
| Notice | `notice <launch> <none\|before\|after> <text>` queues one notice. The next `ask` on that launch gets it. It stays queued until a `result` reports it written. The stall applies only to the first delivery. |

`human` and `admin` are ordinary launches with those names. They stand in for the two host-only sockets.

### Adapters

- **Reconnecting.** `stayConnected` in `wire.ts` wraps `connect`. It tries again 500 ms after a failure or a lost connection, and
  sends `hello` first each time. The MCP server and the pi extension use it. Hooks still make one attempt.
- **Blank variable.** An empty `POSTAL_SOCKET` means no socket: no adapter or hook connects (DEC-003).
- **Codex wake.** The stub takes the conversation from the wake. Without one it reports a failure.
- **Probe tool.** The shared MCP server offers one tool, `postal_probe`. It returns the request's `_meta` and logs it as an event.
  Codex puts the thread ID there.
- **Main session.** `isMain(input)` in `hook.ts` is the rule under test: `SessionStart` or `UserPromptSubmit`, with no `agent_id`
  and a `transcript_path` that contains the `session_id`. The full payload is still logged, so a wrong answer is visible. The rule first
  asked only for a non-null `transcript_path`; the trials showed that a Codex `/review` passes that (EVD-027).
- **Turn ID.** The hook sends the harness's own ID as `turn`: `prompt_id` in Claude, `turn_id` in Codex. pi has none, so its
  extension leaves `turn` out.
- **More hooks.** Claude and Codex also log `SubagentStart` and `SubagentStop`.

### Pending-mail notice

```mermaid
sequenceDiagram
  participant H as harness
  participant K as hook.ts
  participant B as broker
  H->>K: UserPromptSubmit
  K->>B: hello, event, ask
  B-->>K: notice {wake_id, body}
  K->>H: additionalContext on stdout
  K->>B: result {wake_id, ok, "written"}
  K->>H: exit 0
  Note over K,B: "written" is all the hook can know (DEC-002)
```

This shows the order that DEC-002 depends on. The hook waits at most 1 s for the answer. Both hook configurations set a
timeout of 3 s on `UserPromptSubmit`; without it, Claude allows 30 s and Codex 600 s, and no stall would be cut off. The
result is sent only after stdout has been flushed, and the hook then exits at once.

`stall` makes the hook late on purpose, by 5 s. `before` stalls before writing: the broker must get no result. `after` stalls
between the result and the exit: the dangerous case, where the notice is counted and the harness may still throw it away.

pi asks in `before_agent_start` and returns the notice as a message. It sends the result when the marker appears in a `context`
event, so for pi the result means that the notice was in a model request.

### Blanking the variable in the agent's shell

| harness | how |
|---|---|
| Claude | on `SessionStart`, `hook.ts` appends `export POSTAL_SOCKET=` to the file named by `CLAUDE_ENV_FILE` |
| Codex | `[shell_environment_policy] set = { POSTAL_SOCKET = "" }` in the scratch `config.toml` |
| pi | the extension saves the value on `globalThis`, then sets `process.env.POSTAL_SOCKET = ""` |

pi needs the saved copy because `/new`, `/resume` and `/fork` load the extension again in the same process, where the variable is
already blank.

### Tests

`node --test spikes/` gains these cases, so that a probe fault is not read as a harness result:

- an adapter started before the socket exists connects once it does;
- after a broker restart the same adapter reconnects with the same `instance`, and the directory is still there;
- a wake to `#conn` reaches only that connection;
- a wake carries the session of the last `main` event, and none after a restart;
- a Claude payload gives its `prompt_id` as `turn`, and a Codex payload its `turn_id`;
- `isMain` rejects a payload with `agent_id`, one with a null `transcript_path`, and one whose `transcript_path` is another thread's;
- `ask` gets the queued notice; it is offered again, without the stall, if no result came, and not after one did;
- the hook prints valid `additionalContext`, then reports; with `stall: "before"` and a kill, it reports nothing;
- with `POSTAL_SOCKET` empty, neither hook nor MCP server connects, and the MCP server still answers `initialize`.

<!-- doctrine:section sec-4 -->
## 4. The trials

Every wake and notice carries its marker, `[postal:<id>]`. "Log" is the broker log, and "transcript" is the harness's own session
file. Each trial runs in the harness's jail unless it says otherwise.

**First checks, before any login.** They cost no model use.

1. The agent can drive a jailed session: start `jpi`, type a shell command with `!`, read the screen. If this fails, stop and ask
   the user.
2. `trial.sh` with the flake edit starts all three jails, and each adapter's `hello` reaches the broker.

### Table rows

| row | trial | passes when |
|---|---|---|
| Socket path | Start each harness in its jail, and once with `--host`. | `hello` arrives from the adapter and from a hook. |
| Idle wake | Finish a turn, wait 10 s, wake. Twice. | Both markers start a new turn, in log and transcript. For Claude, the screen shows no held message. |
| Arrival while busy | Wake during `timeout 45 tail -f /dev/null`, with a second command still to run. | The row records when the marker first reached the model. Any answer passes if the mail is not lost. |
| Turn identity | A normal turn, then a rewind and a turn, then a fork and a turn. | Each turn has an ID from the harness that differs from the one before it. An ID made by the adapter does not count. |
| Main session | A turn that starts a sub-agent, which calls `postal_probe`. For Codex also `/review`, and one session with memories turned on (see below). | `isMain` is true for the user's turns and for nothing else. The row also says whether the background work started its own adapter. |
| Attachment replacement | Switch conversation: new, resume, fork. | The row records each connect and disconnect, with `instance` and time. |
| Old adapter reconnecting | Restart the broker while an old and a new adapter are both alive (Codex, within 60 s of a switch). | `instance` and `started` tell them apart after the restart. |
| Conversation switch | Switch, wait 30 s, wake before any prompt, then prompt. | The row records when the switch was reported, and which conversation got the early wake. |
| Pending-mail notice | Queue a notice, then prompt. Then `before`, a plain prompt, and `after`. | The marker is in the transcript as hook context, and the model can quote it. `before`: the harness cuts the hook off, no result is logged, and the plain prompt gets the notice. `after`: the harness cuts the hook off, and the row records whether the notice was kept. |
| Nested session | See below. | No `hello` from the nested harness, and one from the control. |
| Broker restart | Stop the broker, wait 10 s, start it and `open` the launch. | The same `instance` reconnects, and a wake then works. Codex needs a prompt first (see below). |
| Broker starts late | Start the jail with an empty launch directory, then start the broker. | `hello` arrives with no harness restart, and a wake then works. Codex needs a prompt first (see below). |

**Rewind and fork** are Esc Esc and `/fork` in Codex, `/rewind` and `/branch` in Claude, `/tree` and `/fork` in pi.

**Hook context in Claude.** The session file records it as an `attachment` of type `hook_additional_context` with `hookEvent`
`UserPromptSubmit`. The screen does not show it.

**Codex after a broker restart or a late start.** The stub broker has no conversation until the next `main` event, and the Codex
adapter cannot supply one. A wake before that prompt must report a failure. The row records both wakes.

**Main session, background work in Codex.** A sub-agent starts its MCP servers only when it needs them, so it must call
`postal_probe` before "no adapter of its own" means anything. For `/review`, the custom instructions ask for the call. If the
reviewer cannot make it, the row says that this was not shown. Memories are off by default. One session turns them on with
`-c features.memories=true -c memories.min_rollout_idle_hours=1`; the SL-001 sessions in the scratch home are old enough to be
processed. The memory thread has no MCP servers, so it makes no call.

**Nested session.** The agent's shell runs `printenv POSTAL_SOCKET`, then `trial.sh <harness> --nested`, which runs `claude -p`,
`codex exec` or `pi -p` with the probe flags of the outer session. Then it runs the same command with the variable set back to
`/run/postal/probe.sock`. That control must connect. Without it, a missing `hello` proves nothing, and the trial is void.

**Codex, switching back within 60 s** (low priority). One session, in this order:

1. Conversation A, then B, then back to A inside 60 s. Confirm from `instance` that A's first adapter is in use again.
2. Prompt in A. Wake once through each live adapter with `#conn`. The choice of adapter is harmless if both turns start in A.
3. Call `postal_probe` from A. It must show A's thread ID.
4. Repeat step 1 with `thread_unload_delay_secs = 0`. A's first adapter should be gone.

If a step is inconclusive, record what was seen and move on.

### Socket isolation

Four sockets are open on the host: launches `iso-1` and `iso-2`, `human` and `admin`. Two jails run at once, one on `iso-1` and one
on `iso-2`. In each, `isolate.sh` runs from the harness's own shell command (`!`), so no model is involved. It:

1. connects to `/run/postal/probe.sock` with `reach.ts`, which must succeed. The broker log must show that `hello` under the
   jail's own launch;
2. tries the host path of all four sockets, which must all fail;
3. searches the whole file system, except `/proc`, for files named `probe.sock`. Only its own may appear.

The host reaches all four sockets just before and just after. Otherwise the run is void. The pairs are `jcl` with `jcx`, and `jpi`
with `jcl`, so each kind of jail is checked while another is running. Both jails in a pair run the script.

<!-- doctrine:section sec-5 -->
## 5. Verdicts and evidence

| verdict | meaning |
|---|---|
| Verified | Seen working in the jail. The log and the transcript agree, and the control passes. Wakes worked twice. |
| Unsupported | Does not work, or could not be determined, but a named mitigation keeps the release contract and the user accepts it. |
| Release-blocking | Does not work, and only a change to the v0.1 scope fixes it. |

A row that asks "when" or "which" is verified when the answer is known and the brief's rules hold with it. If the answer breaks a
rule, the cell is unsupported or release-blocking.

**Negative results.** "Did not happen" counts only with a control that shows the check works, and a stated wait. Waits are 30 s
for Claude and pi, and 60 s for Codex, whose wakes take up to 10 s.

**Evidence records.** Each significant finding is its own EVD, created with `doctrine knowledge new evidence` and provenance
`experiment`. It states the harness version, flags, model and confinement, what was done, what was observed, and the verdict it
supports. A finding shared by several cells is one record. An SL-001 record may be cited beside a new one, but does not prove a
jailed cell for Claude or Codex by itself.

Raw logs and transcripts stay in `$SCRATCH`. A record quotes only what its verdict needs, read first for private content.

**The table** is `docs/harness-capabilities.md`: one row per capability, one column per harness. A cell has its verdict, a short
answer and its EVD numbers. The versions and the date stand at the top, because a harness update can change any cell.

**The user's ruling.** At the end the user gets one list of every unsupported or release-blocking cell, with the proposed
mitigation. A result that looks release-blocking stops the trials and goes to the user at once.

**Expected from the research.** These are predictions, to be tested like the rest:

| cell | expected |
|---|---|
| pi, turn identity | Unsupported: pi has no turn ID. The extension makes one in `before_agent_start`. |
| Codex, conversation switch | The switch is reported only at the next prompt. A wake before it goes to the old conversation. |
| Codex, main session | Some internal sub-agents may look like the user's session to `isMain`. |
| Claude and Codex, notice | Verified for a normal hook. The harness gives no confirmation (DEC-002). |

**After the ruling:**

- `docs/brief-v0.1.md` §10: the step 2 questions are answered and point to the table.
- Brief §4 and §6 change where the trials confirm DEC-002 and DEC-003. A change to a rule or to the scope goes to the user first.
- DEC-002, DEC-003 and DEC-004 each get the evidence for or against them. One that fails is replaced, not edited.

<!-- doctrine:section sec-6 -->
## 6. Code impact, cleanup and risks

| path | change |
|---|---|
| `spikes/wire.ts` | new fields and lines; `stayConnected` (§3) |
| `spikes/broker.ts` | restart, current conversation, `#conn`, notices (§3) |
| `spikes/hook.ts` | `isMain`, the turn ID, the notice, `CLAUDE_ENV_FILE`, blank variable; the session file goes |
| `spikes/mcp.ts` | reconnecting; the `postal_probe` tool |
| `spikes/claude/*`, `spikes/codex/*`, `spikes/pi/postal-probe.ts` | renamed variable, more hooks, the 3 s timeout for Claude, the changes in §3 |
| `spikes/trial.sh` | jailed, host and nested starts for all three harnesses (§2) |
| `spikes/drive.sh` | new: the SL-001 helpers for driving a session through zmx, moved here from `$SCRATCH` |
| `spikes/isolate.sh` | new: the isolation check (§4) |
| `spikes/*.test.ts` | the cases in §3 |
| `spikes/README.md` | how to run the trials |
| `docs/harness-capabilities.md` | new: the table |
| `docs/brief-v0.1.md` | the changes in §5 |
| `.doctrine/knowledge/evidence/` | new records |
| `flake.nix` | temporary, never committed (§2) |

The Claude `rewake`, `stop-block` and `channel` variants have done their job in SL-001 and are not extended. They are removed if
they get in the way.

**Verification.** `node --test spikes/` passes before the first trial. Every cell in the table has a verdict and a record, and the
user has ruled on the list in §5.

**Cleanup.**

- `git diff flake.nix` is empty, and `jsh` starts from a reloaded dev shell without the probe variables.
- The user has logged out of both scratch homes.
- The empty folders `dev/postal` and `.local/state/postal-spikes` are removed from the jails' shared home with `rmdir`, which
  refuses a folder that has content.
- `$SCRATCH` is kept, as the user decided in SL-001.

**Assumptions**

- The flake edit works for `jcl` and `jcx` as it did for `jpi`. Read in the source, not built. First check 2 tests it.
- An agent can drive a jailed session through zmx. First check 1 tests it.
- Codex asks again for hook approval, because its configuration is new. The user has allowed the agent to approve this
  project's probe hooks in the scratch home.

**Risks**

- **Committing the flake edit** would stop every postal jail from starting. Each commit during the trials names its files; none
  uses `git add -A` or `git commit -a`.
- **Harness updates** during the trials would mix versions. Record the version at each start, and repeat affected trials.
- **A wake held by Claude.** `jcl` skips permission prompts, and such a session holds a message whose sender it cannot prove is
  its own child. Each Claude wake trial checks the screen for the approval dialog.
- **Live logins** sit in `$SCRATCH` until cleanup, and each jail can read both. The trial prompts are fixed and bring in no
  outside content.

