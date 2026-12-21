# Harness probes (SL-001, SL-002)

Throwaway probe code. SL-001 showed that mail can wake an idle Claude Code, Codex or pi session. SL-002 tests the rest of what the
broker needs, inside the real jails. The design, with every trial, is `.doctrine/slice/002/design.md`; section numbers below refer
to it. The SL-001 instructions and its other Claude variants are in git history, before SL-002.

| path | what it is |
|---|---|
| `broker.ts` | stub broker on the host, driven by commands on stdin |
| `wire.ts` | line types, `connect`, `stayConnected` |
| `hook.ts` | the hook for Claude and Codex |
| `mcp.ts` | the stdio MCP server shared by the Claude and Codex stubs, with the `postal_probe` tool |
| `claude/`, `codex/`, `pi/` | per-harness stub and fixtures |
| `trial.sh` | starts one session: jailed, with `--host`, or `--nested` |
| `drive.sh` | helpers for an agent that drives sessions through zmx |
| `isolate.sh`, `reach.ts` | the socket isolation check, and one bounded connection attempt |
| `testing.ts` | helpers for the tests |

Tests: `node --test spikes/*.test.ts`

## Setup, once

1. Move an old `codex-home/config.toml` aside, then run `spikes/codex/mkhome.sh`.
2. Put the temporary edit from §2 in `flake.nix`. **Never commit it.** While it is there, no postal jail starts without
   `POSTAL_PROBE_SOCKDIR`, and every commit names its files.
3. The user logs in on the host, in each scratch home:

   ```sh
   CLAUDE_CONFIG_DIR=~/.local/state/postal-spikes/claude-home claude   # /login, then exit
   CODEX_HOME=~/.local/state/postal-spikes/codex-home codex login
   ```

## Running a trial

```sh
source spikes/drive.sh
broker_up
cmd open pi-1
start t-pi-1 pi pi-1 &          # session name, harness, launch; add --host for a host session
screen t-pi-1
turn t-pi-1 pi pi-1 'Reply with the single word ready.'
cmd wake pi-1 extension 'Reply with the single word received.'
ev pi-1
```

Broker commands:

```
open <launch>                               also after a broker restart, on the same directory
wake <launch> <role|#conn> <text>           role: mcp or extension
notice <launch> <none|before|after> <text>  one pending-mail notice, with an optional 5 s stall
                                            (pi gives its own fixed words instead of <text>)
close <launch>                              removes the launch directory
ls                                          live connections
```

- Use a new launch name for each session.
- `result.ok` means that the stub acted. A wake **works** only when its marker, `[postal:<id>]`, starts a new turn.
- Inside a jail, paths under `~/dev/postal/spikes` and the scratch homes are the same as on the host.

## Cleanup

See §6. `$SCRATCH` is kept: the user chose that in SL-001.
