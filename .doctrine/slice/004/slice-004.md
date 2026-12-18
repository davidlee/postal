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
| Unjailed launches | Zsh functions pass a runner to `zmx-new`, with the harness name. It replaces `hcom-run`, which is not used (zmux DEC-022). |
| zmux | Unchanged, as zmux DEC-022 says. IMP-001's mention of zmux was wrong. |

The design run settled the rest: DEC-013 (command shape), DEC-014 (jails), DEC-015 (harness config). See `design.md`.

## Scope & Objectives

- **`postal-launch` and `postal-run`** (DEC-013), in `launcher/`. `postal-launch` runs steps 1–4 of the contract and prints
  `POSTAL_SOCKET`, `POSTAL_RUN` and `POSTAL_LAUNCH_DIR`, or exits 1: silently when step 1 declines, with "no messaging" when a
  later step fails. `--jail-path` makes a launch `jailed`. `postal-run`
  is a POSIX sh runner that passes its environment to `postal-launch` unchanged, exports the two variables, and execs the harness in
  every case. Packaged in postal's flake as
  `postal-launcher`, with the stub launcher's tests moved onto it.
- **Jail module** (DEC-014, `~/flakes/agents`): registers in `add-runtime`, binds `launches/<id>/` read-only at `/run/postal`, sets both
  variables, for the Claude, Codex and pi jails under `hostIntegrations`, named by `postalHarness`, which the named makers set (null turns it off).
  Warns when `postal-launch` is missing. Plus
  tests, README and a `~/flakes` SPEC-003 revision.
- **Host install:** `~/flakes` takes postal as a root input (`github:davidlee/postal`), adds it by an overlay, and lists `postal-launcher`
  in `features/terminal.nix`. Postal is pushed when the slice lands, with the user's consent.
- **Shell functions:** postal ships `shell/postal.zsh` with `claude`, `codex` and a new `pi`, each with `ZMX_NEW_RUNNER='postal-run
  <harness>'`. `~/.config/zsh` sources it and drops its own `claude` and `codex`.
- **Shell blanking** (DEC-015, DEC-003 extended): postal ships `harness/claude/`, `harness/codex/` and `harness/pi/postal.ts`; they are
  installed into the host and jail harness homes (7 files, 5 homes); the pi extension by a git pin of postal (inq-9). An install
  section in `docs/install.md`.

## Non-Goals

- Adapters and agent tools in the real harnesses: step 4. So is Codex's `env_vars` for the postal MCP server.
- Running the broker as a service (CHR-007) and its database role (CHR-005).
- Changing zmux, or the registration format (DEC-006, DEC-009).
- Harnesses other than Claude Code, Codex and pi.
- Removing the `hcom` packages and function from `~/flakes` and `~/.config/zsh`: a `~/flakes` backlog item.
- Launches not started through the jail launchers or the zsh functions.

## Summary

**Done when**, with a broker running on the real runtime directory (`just run "$XDG_RUNTIME_DIR/postal"`):

- `jcl`, `jcx`, `jpi`, and the zsh `claude`, `codex` and `pi`, each become a live launch with the right harness and confinement, and the
  harness sees a reachable socket at `POSTAL_SOCKET`.
- A jail sees only its own launch directory, read-only.
- A harness started from an agent's shell inside a launch registers nothing and gets no socket.
- Outside zmx, or when a step fails or times out, the harness still starts, with neither variable.
- With no broker running, the harness still starts, with both variables. The socket appears when a broker starts (SL-003 design §2).
- The shipped command's tests pass in postal's gate, and the `~/flakes` checks pass.

**Risks**

- Harness config is merged by hand into 7 files in 5 homes (DEC-015), and can drift. The install section and VH items 3 and 6 (notes) check it.
- Research closed the rest: real `zmx list` matches the parser; Node starts in about 50 ms and never execs the harness (DEC-013); Emacs
  starts harnesses through zsh.

## Follow-Ups

- Step 4: Codex `env_vars` naming `POSTAL_SOCKET` and `POSTAL_RUN` in the postal MCP server entry.
- `~/flakes` backlog: remove the `hcom` packages and function.
