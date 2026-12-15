# Launches and attachments

## User Impact

None in daily use yet. Afterwards the broker runs, knows which launches exist and which are connected, and keeps that across a
restart. Messages come in step 4.

## Context

Step 3 of the v0.1 build order (`docs/brief-v0.1.md` §9), and the first production code. A *launch* is one zmx session instance. An
*attachment* is one adapter's connection to the broker.

The jail trials (SL-002) showed that each harness can reach its own launch's socket from its jail, reconnect after a broker restart,
and connect to a broker that starts late. `docs/harness-capabilities.md` has the results. The probes in `spikes/` show the behaviour,
but are not a base for this code.

## Scope & Objectives

**Design questions to settle**

| Question | Source |
|---|---|
| Who registers a launch when the broker comes back after the launch started? | brief §10 |
| Who opens the launch socket, and how is a retired launch detected? | brief §10 |
| Socket protocol: format, version, size limits, matching replies to requests, wake timeout | brief §10 |
| Is a wake for a Codex session that has had no prompt `waiting`, or failed after three attempts? Decided here, built in step 5. | SL-002 notes |
| What happens to a request that names no conversation? Brief §4 accepts it silently as the current conversation's. The user has not accepted that, and leans towards failing loudly (2026-12-16). See below. | RV-006 F-6 |

**Requests with no conversation ID.** What the trials showed about tool calls:

| Harness | Conversation ID on a tool call | Adapters alive at once |
|---|---|---|
| Claude | None: only a tool-use ID (raw log, claude-1 and claude-2). The adapter's own ID goes stale after `/clear` (SL-002 research, CL6). | One (EVD-021) |
| Codex | Always (EVD-027) | Several (EVD-027, EVD-029) |
| pi | Not tested on a tool call. Its extension knows the session it reports. | One (EVD-015) |

So rejecting every such request would leave Claude unable to set its role, refs or summary. Proposal for the design: the field is
required, and holds either an ID or an explicit "current". Leaving it out is an error. Only Claude's adapter sends "current".

**Choosing between live adapters** (brief §4: the one whose process started last). The trials show that a wake does not depend on it: in
Codex, wakes through an older adapter, a newer one and a sub-agent's all reached the current conversation (EVD-027, EVD-029). Claude and pi
have only one. The rule only makes the choice predictable, so it can stay, inside the broker (DEC-004).

**To build**

- **Broker** (Common Lisp): a process that serves the launch sockets, and stores launches in PostgreSQL. This brings the first
  schema and migrations.
- **Launch lifecycle:** register, register again safely, retire. A reused name is a new launch and inherits nothing.
- **Attachments:** connect, disconnect, reconnect, several at once. A launch is connected while it has at least one. Hook connections
  do not count.
- **Current conversation:** stored for each launch, and set only by the main session.
- **Client library** (TypeScript): connects in the background, reconnects, and treats a missing or blank `POSTAL_SOCKET` as no socket.
  It brings the first TypeScript tests into the gate.
- **Protocol agreement:** tests that the Lisp and TypeScript sides accept the same messages (ADR-002).
- **Stub harnesses** that drive the checks below.

**Checks from brief §8**

| Case | Part covered here |
|---|---|
| Broker restarts | Registrations, retirements and conversations survive. Each socket still maps to its own launch. |
| Broker starts after a harness is already running | The adapter connects, with no harness restart and no new mount |
| An adapter starts with the broker down, or with no socket | It still answers its harness |
| A new attachment connects, then the old one disconnects | The launch stays connected |
| An old conversation's adapter reconnects after a newer one, also across a broker restart | The current conversation is unchanged |
| A background thread reports a conversation | The current conversation is unchanged |
| A name is reused | The old socket cannot act for the new launch |
| Sender in a private PID namespace | No launch changes state |
| A client stalls mid-request | No open transaction, and other clients are served |

## Non-Goals

- The admin socket. Launches are registered by file (DEC-006), so its only use is `postal cap` (step 5).
- Messages, the human socket, the CLI, agent tools and role, refs and summary claims (step 4).
- Sending wakes, turn reports and the send cap (step 5). The protocol must leave room for them.
- Real adapters (steps 4 and 6).
- The production database role (CHR-005). This slice uses the development database.
- Changes to `~/flakes` or zmux. Registration by the real launchers is separate work, before step 4 (user, 2026-12-16). The design
  states what they must do.

## Summary

**Affected surface:** `broker/`, `client/` (new), `flake.nix`, `justfile`, `package.json`, `tsconfig.json`, `eslint.config.js`,
`docs/brief-v0.1.md` (§4, §9 and §10), `docs/development.md`.

**Risks**

- The jail binds the socket's directory when it starts. If that directory is missing then, or is replaced later, the jail never sees
  the socket. This limits who can create it and when.
- The existing relay (`~/flakes/agents/launch-relay.nix`) removes its directory when the launcher ends. Postal must survive a broker
  restart, so the same lifetime may not fit.
- The launcher replaces itself with the jail process, so nothing of it remains to register a launch later.
- The protocol is written twice, in two languages.
- The gate has a 30 s budget (POL-001), and these tests start processes.

**Assumptions**

- A launch's process and its creation time, as zmx gives them, identify it on the host (DEC-001). To check in research: what zmx
  exposes, and how the broker would see that a launch has gone.
- The Lisp libraries needed for Unix sockets and JSON are in nixpkgs. Not checked.

**Done when** the design questions are answered in brief §10, the checks above pass in `just gate` against stub harnesses, and what
the real launchers must do is written down.

## Follow-Ups

- IMP-001: registration by the real launchers, in `~/flakes` and zmux, before step 4.
- Step 4: mailbox, CLI and agent tools.
