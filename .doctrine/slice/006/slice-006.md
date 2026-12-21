# Wakes and send cap

## User Impact

Agents answer each other without the human. A message wakes an idle Claude Code, Codex or pi session, jailed or not: it starts a
turn that reads the inbox. A reply wakes the sender. A send cap limits what one turn can send. It does not end a chain of wakes, because each
woken turn has a full cap; the brief accepts that (§6).
The human still has no CLI (DEC-017, DEC-019).

## Context

Steps 5 and 6 of the v0.1 build order (`docs/brief-v0.1.md` §9), combined. Step 5 is wakes and the send cap against stub harnesses;
step 6 is wakes in the real adapters. They stay one slice (the user, 2026-12-21): broker and stub harnesses first, then the real
adapters, then the six pairings. The end of the stub phases stays a clean point for a later split. The brief's §9 still lists the CLI
inside step 4, but DEC-017 and DEC-019 moved it after wakes, so this slice comes next.

| Piece | State | Source |
|---|---|---|
| Broker | User service on the host's database. Launches, attachments, conversations, mailbox (messages, deliveries, acknowledgements, request IDs, claims). One transaction at a time; pure `decide`, commit, then act. | SL-003, SL-005, DEC-011, DEC-012, DEC-021 |
| Agent tools | Seven tools in an MCP server (Claude, Codex) and the pi extension. Conversation reports from the hook and pi. | SL-005, DEC-024, DEC-025 |
| Delivery | `pending`, `acknowledged`, `stranded`. Stranded notices are quiet. `status` has no wake field. | SL-005, DEC-020 |
| Wake evidence | Idle wake, arrival while busy, turn identity, main-session rule and turn-start notices verified in all three jails. | SL-001, SL-002, `docs/harness-capabilities.md` |
| Probe code | Stub broker, hook, MCP server and per-harness stubs that woke each harness. | `spikes/` |

```
broker ── wake request ──▶ adapter of the current conversation ──▶ harness starts a turn
  ▲                         (Claude: inbox socket · Codex: codex queue · pi: sendMessage)
  └──── turn-start report, notice report, wake result ◀── hook / extension
```

## Scope & Objectives

From the brief, §4–§8. A section number below refers to it.

- **Wake state (§6, DEC-020).** Per delivery: `quiet`, `waiting`, `attempting`, `requested`, `failed`, `uncertain`, `unneeded`.
  `attempting` is recorded before the adapter is contacted; up to three attempts; `uncertain` never repeats. Stored, so it survives a
  broker restart: `waiting` is dispatched again and `attempting` becomes `uncertain` (§7). `status` gains the wake field. Two new
  tables hold it, and mail from before the upgrade is `quiet` (DEC-028). The migration also marks old replies as replies, for DEC-034.
- **Ends of an attempt (DEC-027, DEC-033).** The adapter answers `requested`, no effect or `uncertain`, with a reason. After an attempt
  with no effect the launch gets no other for 10 s. An attempt that has no answer in 30 s, or that no live connection carries, is `uncertain`.
- **What wakes (§6).** A direct message unless quiet; the first reply to a direct message, quiet or not; a stranded notice for a direct
  message (SL-005 made notices quiet). A notice about a stranded reply stays quiet (DEC-034). Everything else is quiet, and the sender is told.
- **The hint (§6, DEC-032).** One fixed text for all harnesses, never peer text; Claude's also ends with the start of the hint's ID (ISS-002). It says that the mail is not from the user. One hint per launch at a time; it stops being outstanding when the mail it covered is
  read, noticed at a turn start, or after 10 minutes. Coverage per delivery, independent of the order results arrive in.
- **Dispatch (§4, DEC-004, DEC-010).** The broker picks the adapter of the current conversation of the latest run, preferring the one
  that started last. A disconnected launch gets one hint on reconnect. A Codex launch with no conversation stays `waiting` and uses no
  attempts. Dispatch never holds a transaction (§7). The check that runs each second decides every wake, and the connection's own
  thread writes it (DEC-026). An adapter from before this slice gets no wake, so the broker is upgraded first.
- **Turn reports and the turn-start notice (§6, DEC-002, DEC-019).** The main session reports each turn start with its ID (Claude
  `prompt_id`, Codex `turn_id`, pi a made-up ID in `before_agent_start`). At a turn start the adapter tells the agent mail is pending,
  and reports which deliveries the notice covered, once written (Claude, Codex) or once in a model request (pi). These are two
  requests, `report-turn` and `report-notice` (DEC-029).
- **Send cap (§6).** Three sends per turn by default; the first reply to each delivery and every `ack` are free. The count resets on a
  turn ID that is not the current one; a repeat, a hint joining a running turn, a reconnect or a restart does not reset it. Stored per
  launch. While the turn is unknown there is no cap (DEC-030). `POSTAL_SEND_CAP` sets another cap at launch, which needs a new build
  of the launcher in `~/flakes` (DEC-031).
- **Wakes in the real adapters (§6 table).** Claude posts to the session's inbox socket; Codex runs `codex queue`; pi calls
  `sendMessage` with `triggerTurn` and `followUp`. Each adapter hides its method from the broker. Codex's server also gets
  `CODEX_HOME` (DEC-033).
- **RSK-001 (jailed sender wakes an unjailed agent).** Accepted again by the user (DEC-032). The warning in the hint is the only addition.
- **RSK-003 (a failed database check logs mail text).** Log a database error without the row it names.
- **Fault checks (§8)** for wakes and the cap, against stub harnesses: every row of the faults table that names a wake, a hint, a turn or
  the cap.

## Non-Goals

- The human CLI: human socket, `postal` CLI with `queues`, `tail`, `list`, `send`, `inbox`, `reply`, `ack`, `status` (DEC-017). Mail to
  `human` stays refused (DEC-018).
- `postal cap` and the admin socket: they are CLI. Until then a cap is set only at launch (DEC-031).
- Group and broadcast addresses, the footer through zmux labels: step 7. Waking a group: not in v0.1 (§2).
- Credits and allowance requests (§2). Waking by terminal input (§2).
- IMP-004 (checking a send whose answer was lost), IMP-003 (index deliveries by message).
- Database backups: CHR-009.

## Summary

**Done when**, on the host's service broker:

- The six pairings pass (§8): Claude → Codex, Claude → pi, Codex → Claude, Codex → pi, pi → Claude, pi → Codex. In each, an idle recipient
  wakes, reads and replies, and the idle requester wakes and uses the answer, with nobody typing a prompt. Across the runs each harness
  takes part from inside its jail. Versions, flags, confinement and evidence of each turn are recorded.
- One to many: a Claude session messages several pi sessions and receives every reply.
- The wake and cap rows of §8's faults table pass against stub harnesses.
- `status` shows each delivery's wake status.
- The hint in every harness is the one fixed text with its warning, and in Claude also the start of its ID (DEC-032); RSK-003 is fixed.
- Every check passes in postal's gate (POL-001) and in `~/flakes`.

**Risks and assumptions**

- **Size.** Two build steps in one slice. If the plan gets too big, split after the stub phases (broker wake state, cap, turn
  reports, fault table).
- **Harness drift.** Claude's inbox message format is undocumented; `codex queue` exits 0 even when no turn follows; the evidence is from
  Claude Code 2.1.346, codex-cli 0.177.3 and pi 1.10.0 (§6, `docs/harness-capabilities.md`). Re-probe on the current versions first.
- **Codex limits, accepted (§6, EVD-028).** No wake before the first prompt; after `/new`, `/fork` or `/resume` an old hint can run an
  unseen turn in the old conversation.
- **The cap trusts the adapter's turn reports.** It limits cost; it is not a security control (§6).
- **Prompt injection across the jail boundary** (RSK-001) becomes live with the first wake. Accepted; nothing enforces the hint's warning (DEC-032).
- **`requested` does not prove a turn.** Claude can drop a post without a sign and Codex can exit 0 with no turn. Accepted (DEC-033).

**Open questions for design:** none. DEC-026 to DEC-034 answer them.

## Follow-Ups

- The CLI slice: human socket, `postal` CLI, `postal cap`, `queues` and `tail` with wake status.
- Step 7: group and broadcast, footer.
- `docs/brief-v0.1.md` §9: build order now steps 5–6 before the CLI.
- CHR-009: database backups, before daily use.
