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

**Design questions, settled with the user on 2026-12-16**

| Question | Answer |
|---|---|
| What is a launch when its session holds a shell? | One launch per zmx session instance (DEC-005) |
| Who registers a launch, who opens its socket, and how is a retired launch detected? | The launcher writes a file. The broker opens the socket, and watches the session's process in `/proc` (DEC-006). |
| Can agents misuse those files? | Five rules close the accidental cases (DEC-009) |
| Socket protocol | JSON lines; additions keep the version (DEC-007) |
| A request that names no conversation (RV-006 F-6) | An error. Claude, whose tool calls carry no ID, says `current` (DEC-008). |
| A wake for a Codex session that has had no prompt | Stays `waiting`. Built in step 5 (DEC-010). |
| Transactions | One at a time (DEC-011) |
| How the broker is layered | A pure core decides. The broker commits, then acts (DEC-012). |
| Tests | Mostly unit tests, shared protocol examples, and a few end-to-end tests |

The rule for choosing between live adapters (brief §4: the one whose process started last, among those of the launch's latest run) stays inside the broker (DEC-004). A wake does not
depend on it: in Codex, an older adapter, a newer one and a sub-agent's all reached the current conversation (EVD-027, EVD-029).

**To build**

- **Broker** (Common Lisp): a process that serves the launch sockets, and stores launches in PostgreSQL. This brings the first
  schema and migrations.
- **Launch lifecycle:** register, register again safely, retire. A reused name is a new launch and inherits nothing.
- **Attachments:** connect, disconnect, reconnect, several at once. A launch is connected while it has at least one. Hook connections
  do not count.
- **Current conversation:** stored for each launch, and set only by the main session of the launch's latest run. A *run* is one start of a
  harness in the launch.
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
| An earlier run reports a conversation late (added by RV-007) | The current conversation is unchanged |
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

- A launch that is retired by mistake cannot come back. The broker retires one only when its process has ended, and does nothing when it
  cannot tell.
- A jail keeps the directory that it mounted at its start. If the broker replaced that directory, the jail would never see the socket again.
  The broker therefore never creates or replaces it, also not across a restart.
- The launcher depends on the text output of `zmx list`, checked with zmx 1.0.2. If it changes, new runs have no messaging.
- The protocol is written twice, in two languages. Shared examples test that both sides agree.
- The gate has a 30 s budget (POL-001), and these tests start processes.

**Assumptions**

- The process that zmx starts for a session is gone within a second of the session's end, and not before. Tried with zmx 1.0.2: `zmx kill`, a
  killed daemon, a hung daemon, and a shell that exits with and without a background job.
- The broker runs on the host, in the same PID namespace as the launchers. Elsewhere it retires nothing.

**Done when** the design questions are answered in brief §10, the checks above pass in `just gate` against stub harnesses, and what
the real launchers must do is written down.

## Follow-Ups

- IMP-001: registration by the real launchers, in `~/flakes` and zmux, before step 4.
- Step 4: mailbox, CLI and agent tools.
