# Real launchers register launches

## User Impact

Not yet visible in daily use. Afterwards every interactive harness the user starts, jailed or not, is a live launch in the broker, with
its socket reachable where the harness runs. Step 4 (mailbox, CLI and agent tools) builds on this.

## Context

IMP-001. SL-003 settled what a launcher must do (its design, section 2, "What a launcher must do") and modelled it in
`tests/launcher.ts`, with stub harnesses. No real launcher does any of it yet. Step 4 of the v0.1 build order runs in the real harnesses,
so it needs this first.

**How harnesses start today**

```
jailed:    jcl / jcx / jpi  (~/flakes/dev-envs shorthands)
             └─ zmx-new ─► <name>-direct ─► jailed-<name> launcher (~/flakes/agents/jailed-agents.nix) ─► bwrap ─► harness
unjailed:  claude / codex   (zsh functions, ~/.config/zsh/functions.zsh)
             └─ ZMX_NEW_RUNNER=hcom-run zmx-new <harness> ─► hcom-run <harness> ─► harness
```

**Decided with the user on 2026-12-18**

| Question | Answer |
|---|---|
| Where the registration logic lives | Postal ships it: a command built from `tests/launcher.ts`, exported by postal's flake. One implementation of the contract, beside the broker that reads it. |
| Which repo holds the slice | Postal. The other repos are named surface. |
| Jailed launches | The jail launcher in `~/flakes/agents` calls the command from an `add-runtime` snippet, mounts the launch directory read-only, and sets the variables to the in-jail path. |
| Unjailed launches | The zsh functions pass the command as `zmx-new`'s runner, with the harness name: `ZMX_NEW_RUNNER='postal-launch claude'`. It replaces `hcom-run`, which is not used (zmux DEC-022). |
| zmux | Unchanged, as zmux DEC-022 says. IMP-001's mention of zmux was wrong. |

Command name `postal-launch` is a placeholder until design.

## Scope & Objectives

- **The shipped command.** Steps 1–4 of the contract (check, find the launch ID, create the launch directory, write the registration), then
  either exec the harness with `POSTAL_SOCKET` and `POSTAL_RUN` set (runner form), or report the launch directory and run ID to a jail
  launcher (jail form). Starts the harness, or lets it start, in every case. Packaged in postal's flake, with the stub launcher's tests
  moved onto it.
- **Jail launchers** (`~/flakes/agents`): an option that registers, binds `launches/<id>/` read-only, and sets both variables, for Claude,
  Codex and pi. The socket path length is checked on the host and in the jail.
- **Unjailed launches** (`~/.config/zsh/functions.zsh`): `claude` and `codex` use the new runner; `pi` gets a function of its own.
- **Codex config** names `POSTAL_RUN` as well as `POSTAL_SOCKET` in its MCP server's `env_vars`.
- **Agent shell blanks `POSTAL_SOCKET`** in each real harness, also when the harness had no socket (DEC-003, extended 2026-12-16), so a
  nested harness neither registers over the main run nor uses its socket.

## Non-Goals

- Adapters and agent tools in the real harnesses: step 4.
- Running the broker as a service (CHR-007) and its database role (CHR-005).
- Changing zmux, or the registration format (DEC-006, DEC-009).
- Harnesses other than Claude Code, Codex and pi.
- Launches not started through the jail launchers or the zsh functions.

## Summary

**Done when**, with a broker running (`just run`):

- `jcl`, `jcx`, `jpi`, and the zsh `claude`, `codex` and `pi`, each become a live launch with the right harness and confinement, and the
  harness sees a reachable socket at `POSTAL_SOCKET`.
- A jail sees only its own launch directory, read-only.
- A harness started from an agent's shell inside a launch registers nothing and gets no socket.
- Outside zmx, with no broker, or when a step fails or times out, the harness still starts, with neither variable.
- The shipped command's tests pass in postal's gate, and the `~/flakes` checks pass.

**Risks and open questions**

- The `zmx list` line format comes from research notes. The stub's parser never met real output (SL-003 notes, "Open").
- Where each harness's shell blanking is configured, for jailed and unjailed runs: harness config, a hook, or an extension.
- Node on every interactive harness start: start-up time, and Node leaves SIGPIPE and SIGXFSZ ignored in what it execs (SL-003 notes,
  PHASE-10).
- How `~/flakes` takes postal's package: a flake input, and what a postal change then costs to roll out.
- Emacs (`dl-zmx.el`) may start harnesses without the zsh functions. To check in research.

## Follow-Ups

- None yet.
