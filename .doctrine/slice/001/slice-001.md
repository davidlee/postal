# Harness wake spikes

## User Impact

None directly. This slice produces evidence. Afterwards we know, per harness, whether a postal
message can start a turn in an idle agent without typing into its terminal, and what each
harness reports at turn and conversation boundaries. Every later postal design choice depends on
this: the CHR-002 v0.1 rescope, the release gate (RV-001 F-9), and DEC-001's conversation
claims.

## Context

From CHR-001. Postal is zmux's agent mailbox, built as its own repository (zmux DEC-022). The
briefs (RFC-001) assume each harness can be woken through its own entry point. None of those
paths is verified on this host:

- **Claude Code.** Custom channels (`--dangerously-load-development-channels`) are a research
  preview. Whether they work on a personal account is unknown (zmux RFC-001 Next #1).
- **Codex.** `codex queue --thread` may need the shared daemon. zmux's launchers run the TUI with
  `--no-daemon`, because hooks on the shared daemon lose session context (zmux EVD-015).
  Agent Intercom's Codex wake refuses `--no-daemon` (zmux DEC-013).
- **pi.** A pi extension's `sendMessage` with `triggerTurn` is claimed but unverified here. pi
  runs only jailed. v0.1 supports jpi only (RV-001 F-11).

Constraints:

- **DEC-001.** Address by launch; one socket per launch is the identity; conversation claims
  clear on a conversation switch.
- **CON-001.** End-of-turn events are not guaranteed: an Esc interrupt in Claude fires no `Stop`
  (zmux EVD-014).
- **RSK-001.** Jail-to-host wakes are accepted for now.
- **zmux CON-003.** Live checks are done by hand and recorded as evidence.

## Scope & Objectives

One stub broker and four probes. Each probe ends in evidence records (EVD) giving versions,
flags, confinement, method and observed turn behaviour.

0. **Research round.** Before any probe, a cited research artefact on:
   - Claude Code's channels reference: the MCP notification shape, enablement, account limits;
     and the hook semantics for `Stop`/`decision: block`, `SessionStart` sources and timeouts.
   - Codex: `codex queue`, the app-server, `--no-daemon`, `CODEX_HOME`, hook inputs (session
     ID), and how the sandbox treats AF_UNIX sockets.
   - pi's extension API: `sendMessage`, `triggerTurn`, idle/busy events, session switch events.

   Pi delegates do the research. I verify the load-bearing claims.
1. **Stub broker.** A minimal socket listener that logs connections and messages and can push a
   wake hint to a connected adapter. No Postgres and no durable state. It runs on the host, with
   one socket per probe launch (the DEC-001 shape).
2. **Claude.** Probe each of these on an idle host Claude Code (design inq-2):
   - (a) the cross-session inbox socket: the stub MCP server, a child of Claude, posts to its
     own session's `CLAUDE_CODE_MESSAGING_SOCKET`. The message line format is undocumented;
     find it or record it as unusable;
   - (b) an `asyncRewake` hook that waits on the broker and exits 2;
   - (c) a stub stdio MCP channel server (`--dangerously-load-development-channels`);
   - (d) only if (a)–(c) all fail: a `Stop` hook that waits for mail and returns
     `decision: block`. Record the hook timeout and the effect on zmx `state`.

   Record whether a busy session queues the message or is interrupted by it. Sessions run on
   the real account with a scratch `CLAUDE_CONFIG_DIR` (inq-7).
3. **Codex.** `codex queue --thread <id>` against an idle `--no-daemon` TUI:
   - run it from the host shell, and from a stub stdio MCP server that Codex spawns;
   - record which `CODEX_HOME` it needs;
   - record whether the idle TUI starts a turn, and how long pickup takes. Primary run: no
     daemon, no `--resume`. Variants: (i) a shared daemon running, no `--resume`; (ii)
     `--resume` with no daemon. Never `--resume` with a daemon running (inq-4, brief Q23);
   - record whether an Esc-interrupted thread still wakes.
4. **pi under jpi.** A stub extension calls `sendMessage` with `triggerTurn` when the stub
   broker pushes. Test an idle agent and a busy one (queued or steering?).
5. **Cross-harness.** For each harness, record:
   - whether a hook or event reports a conversation switch (`/resume`, `/clear`, or the
     equivalent) with the new ID, and whether it does so at the switch or only on the next turn;
   - which session ID the end event reports (Claude/Codex `Stop`, pi `agent_settled`), as
     CHR-001's "identity in the end hook";
   - whether an Esc interrupt fires the interrupt event (Claude/Codex `Interrupt`, pi
     `agent_settled.aborted`), which ID it carries, and whether any end event also fires;
   - whether a socket bound into a jpi jail can be reached from inside it;
   - whether that socket can be reached from Codex's shell sandbox (`workspace-write`).

## Non-Goals

- The broker, the schema, Postgres, the journal and the CLI (CHR-002 and later slices).
- Production adapters. The stubs are thrown away. They may live under `spikes/` and are not a
  design.
- Changing nix-config launchers. The jpi probe binds the socket directory through a
  temporary, uncommitted `devEnv.mounts` entry in postal's `flake.nix` (inq-5); nothing in `~/flakes` changes.
  If that proves impossible, `/consult` first.
- pox, Codex or Claude in jails beyond what probe 5's reachability check needs, and quotient
  workers.
- PTY injection. It is noted as the Claude fallback (CHR-001) but not built here.

## Summary

Affected surface:

- `spikes/`: the stub broker, stub MCP servers and the pi extension (throwaway).
- `flake.nix` (postal): the probe socket mount, for the pi trials only, then reverted (inq-5).
- `.doctrine/knowledge/evidence/`: one EVD per independently citable result, about 11 (inq-8).
- `.doctrine/slice/001/research/`: the research artefact.
- Scratch homes (`CLAUDE_CONFIG_DIR`, `CODEX_HOME`, pi home) under `~/.local/state/postal-spikes`,
  never the real ones, except where a probe needs the real account (Claude channels). Record
  that explicitly.

Risks:

- Claude channels may need org enablement that a personal account lacks. That outcome is a valid
  result: it triggers the F-9 fallback decision.
- `codex queue` behaviour may differ across Codex versions. Pin the version observed.
- Probes against real accounts consume quota and may touch real config. Use scratch homes where
  possible.

Open questions:

- ~~Can a jpi jail take an extra socket bind without editing `jailed-agents.nix`?~~ Yes, via the
  project's `devEnv.mounts` (research.md, inq-5). The probe confirms it.
- Does Codex's shell sandbox permit `connect()` on a bound AF_UNIX socket? Source says no
  (seccomp denies `connect`; research.md CX9). MCP servers run unsandboxed (CX10). The probe
  confirms it.

Done when every probe in 2–5 has an EVD record with a clear result (works / does not work /
gated, with the reason), and CHR-001's questions are answered or explicitly marked unanswerable
on this host.

## Follow-Ups

- CHR-002: rescope v0.1 against the results.
- If Claude's channel probe fails: decide between a host-only PTY wake for unjailed Claude and a
  relaxed release gate (RV-001 F-9).
- If `codex queue` fails under `--no-daemon`: decide on Codex's recipient path (a daemon per
  launch, or next-turn delivery).
