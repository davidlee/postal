# Harness wake spikes (SL-001)

Throwaway probe code. It tests whether an idle Claude Code, Codex or pi session starts a turn when
mail arrives. The design is `.doctrine/slice/001/design.md`; section numbers below refer to it.

| path | what it is |
|---|---|
| `broker.ts` | stub broker on the host, driven by commands on stdin |
| `wire.ts` | line types, `connect`, `lines` |
| `hook.ts` | Claude and Codex hook: `log`, `rewake`, `stop-block` |
| `mcp.ts` | the stdio MCP server shared by both MCP stubs |
| `claude/`, `codex/`, `pi/` | per-harness stub and fixtures |
| `reach.ts` | one bounded connection attempt: exit 0 reached, 10 error, 11 no answer in 5 s |

Tests: `node --test spikes/`

## Setup, in every terminal

```sh
export SCRATCH=$HOME/.local/state/postal-spikes
export POSTAL_REPO=$HOME/dev/postal
export POSTAL_PROBE_ROOT=$SCRATCH/run
mkdir -p -m 700 $SCRATCH $SCRATCH/work
launch() { export POSTAL_PROBE_STATE=$POSTAL_PROBE_ROOT/$1 POSTAL_PROBE_SOCKET=$POSTAL_PROBE_ROOT/$1/probe.sock; }
```

Start the broker in its own terminal, and keep it running for all trials:

```sh
node $POSTAL_REPO/spikes/broker.ts
```

```
open <launch>                  wait for "opened" before starting the harness
wake <launch> <role> <text>    role: mcp, extension or hook-wake
close <launch>                 removes the launch directory
ls                             live connections, with role and pid
```

- Use a new launch name for each harness start, for example `claude-inbox-1`.
- Log: `$POSTAL_PROBE_ROOT/broker.log.jsonl`. Follow it with
  `tail -f … | jq -c '[.ts,.launch,.conn,.dir,.line]'`.
- If a stopped broker left a launch directory behind, `open` fails with `EEXIST`. Delete that
  directory or pick another name.
- Stubs do not reconnect. If the broker restarts, restart the harness too.
- `result.ok` means the stub acted. A wake **works** only when the marker `[postal:<wake_id>]`
  appears in a new turn.

Order: pi, Codex, Claude.

## 1. pi, under `jpi` (§5)

**Temporary flake edit. Never commit it.** In `flake.nix`, set:

```nix
passthru.devEnv = {
  env = {};
  mounts = [ { from = "$POSTAL_PROBE_SOCKDIR"; to = "/run/postal"; mode = "ro"; } ];
  hostEnv = [ "POSTAL_PI_DELIVER" ];
};
```

Check it with `nix eval .#dev-tools.passthru.devEnv`, then reload the dev shell so that `jpi` is
rebuilt. Until the edit is reverted, no postal jail starts without `POSTAL_PROBE_SOCKDIR`.

```sh
# broker: open pi-1
cd $POSTAL_REPO
export POSTAL_PROBE_SOCKDIR=$POSTAL_PROBE_ROOT/pi-1 POSTAL_PI_DELIVER=followUp   # or steer
jpi -e /workspace/postal/spikes/pi/postal-probe.ts
```

Before the first trial, check that the log shows the extension's `hello`. This also settles whether
`POSTAL_PROBE_SOCKDIR` passes through `zmx-new`. The `config` event shows the delivery mode in use.

1. Idle: finish a turn, then `wake pi-1 extension ping`. Expect `before_agent_start` with
   `messageType: "custom"` and the marker.
2. Busy, once with `followUp` and once with `steer` (new launch each): ask for `sleep 30`, then a
   second command. Send the wake during the sleep. The `context` event whose `firstSeen` holds the
   wake id gives the model request that first carried it.
3. Session switch: `/new`, `/resume` of the first session, `/fork`. Wake again after a switch.
4. Esc, in a separate session: during a streamed response, and during a tool call (§6).
5. Reachability: run `reach.ts` on the host, then from pi's shell tool, then on the host again.
   Both host runs must exit 0.

   ```sh
   node $POSTAL_REPO/spikes/reach.ts $POSTAL_PROBE_ROOT/pi-1/probe.sock host       # host
   node /workspace/postal/spikes/reach.ts /run/postal/probe.sock pi                # in jpi
   ```

**Then revert the flake edit**: `git diff flake.nix` must be empty, and after a dev shell reload
`jsh` must start.

## 2. Codex, on the host (§4)

```sh
$POSTAL_REPO/spikes/codex/mkhome.sh          # once, before the login
export CODEX_HOME=$SCRATCH/codex-home
codex login                                  # once
# broker: open codex-1
launch codex-1; cd $SCRATCH/work; codex --no-daemon
```

Record the hook trust question, and approve it by hand. Finish one turn before the first wake: the
thread id is saved only when a turn starts. Check that the log shows a `hello` from the stub
(`mcp`) and from a hook (`hook`). Wait 60 s before calling a wake failed.

| run | how |
|---|---|
| primary | no daemon (`$CODEX_HOME/app-server-control/app-server-control.sock` absent); `wake codex-1 mcp ping` |
| baseline | host shell: `date +%s.%N; codex queue --thread $(cat $POSTAL_PROBE_STATE/session) --message "[postal:manual-1] ping"` |
| (i) | `codex app-server daemon start`, `wake codex-1 mcp ping`, then `codex app-server daemon stop` |
| (ii) | no daemon; the baseline command with `--resume` and marker `manual-2` |
| interrupted | Esc on a running turn, then wake |
| busy | ask for `timeout 60 tail -f /dev/null`, then wake while it runs |

Never use `--resume` while a daemon runs. Host shells need `CODEX_HOME` and `launch codex-1` set.

Boundary session (§6), new launch: switch threads and back; Esc during a response, a tool call and
an approval dialog.

Reachability: `reach.ts $POSTAL_PROBE_SOCKET host` on the host, then ask Codex to run
`node <repo>/spikes/reach.ts <socket path> codex`, then the host again. Record the sandbox mode, and
whether Codex declined, asked for approval, failed before `started`, or printed an error.

## 3. Claude, on the host (§3)

```sh
export CLAUDE_CONFIG_DIR=$SCRATCH/claude-home
cd $SCRATCH/work; claude                     # once: /login, then exit
```

Check that the credentials file is in `$CLAUDE_CONFIG_DIR` and that `~/.claude` is unchanged.
For each variant: broker `open <launch>`, then `launch <launch>; cd $SCRATCH/work`, then:

```sh
S=$POSTAL_REPO/spikes/claude
# (a) inbox: wake <launch> mcp ping
POSTAL_STUB_MODE=inbox claude --strict-mcp-config --settings $S/settings-inbox.json --mcp-config $S/mcp.json
# (b) asyncRewake: wake <launch> hook-wake ping
claude --strict-mcp-config --settings $S/settings-rewake.json
# (c) channel: wake <launch> mcp ping
POSTAL_STUB_MODE=channel claude --strict-mcp-config --settings $S/settings-channel.json --mcp-config $S/mcp.json \
  --dangerously-load-development-channels server:postal
# (d) only if (a)-(c) all fail: wake <launch> hook-wake ping
claude --strict-mcp-config --settings $S/settings-stop-block.json
```

For each of (a)-(c): an idle wake, a busy wake (during `timeout 60 tail -f /dev/null`), then a second
idle wake.

- (b): before each wake, `ls` must show exactly one `hook-wake`, with the pid of the latest `armed`
  event. A turn started by hand leaves the earlier waiter alive. If there are two, start a new
  launch.
- (c): accept the startup confirmation by hand, and record its text.
- (d): has its own procedure in §3. Run it inside a zmx session, with
  `~/dev/zmux/harness/claude/settings.json` copied to `$CLAUDE_CONFIG_DIR/settings.json` so that
  zmx `state` is reported.

Boundary session (§6), variant (a), new launch: `/clear`, then `/resume` of the first session; Esc
during a response, a tool call and an approval dialog. After Esc, watch for 90 s, then finish a
normal turn as the control.

## 4. Cleanup (§7)

Only after every evidence record is written and its excerpts are read for private content:

```sh
# broker: Ctrl-D closes every launch
CLAUDE_CONFIG_DIR=$SCRATCH/claude-home claude      # /logout, then exit
CODEX_HOME=$SCRATCH/codex-home codex logout
git -C $POSTAL_REPO diff --stat flake.nix          # must be empty
rm -rf $SCRATCH                                    # live credentials and raw logs
```
