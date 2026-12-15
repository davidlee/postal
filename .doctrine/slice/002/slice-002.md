# Jail trials and harness capability table

## User Impact

None directly. This slice produces evidence. Afterwards we know, for Claude Code, Codex and pi, which of the behaviours that
v0.1 assumes hold inside a jail, and which need a mitigation or a change of scope.

## Context

Step 2 of the v0.1 build order (`docs/brief-v0.1.md` §9). The harness wake spikes (SL-001) woke pi inside its jail, but Claude
and Codex only on the host. The second Astra review (CHR-002) asked for explicit exit criteria, so that a partly successful
trial does not become an assumption in the broker.

What is already known:

| Fact | Evidence |
|---|---|
| Idle wakes work: Claude and Codex on the host, pi under jpi | EVD-007, EVD-001, EVD-002 |
| A socket mounted into jpi can be reached from pi and its shell | EVD-005 |
| Codex reports a switch only at the next prompt. Its old MCP server stays connected for 60 s, and its background threads report on the launch's socket. | EVD-003 |
| Claude and pi report a switch at once | EVD-009, EVD-004 |

## Scope & Objectives

Extend the SL-001 probes in `spikes/` (stub broker, MCP stubs, pi extension) just enough to fill in this table. The results go
in a new `docs/harness-capabilities.md`. Each cell cites its evidence, and each significant finding is its own evidence record.

| Verdict | Meaning |
|---|---|
| Verified | Seen working in the jail. The broker log and the harness's own transcript agree, and the control passes. Wakes must work twice. |
| Unsupported | Does not work, or could not be determined, but a named mitigation keeps the release contract and the user accepts it. |
| Release-blocking | Does not work, and only a change to the v0.1 scope fixes it. |

The user rules once, at the end, on every unsupported or blocking cell. A result that looks release-blocking stops the trials
and goes to the user at once.

| Capability | Question |
|---|---|
| Socket path | Does `POSTAL_SOCKET` reach the adapter, jailed and unjailed? Codex passes only the variables its config names. |
| Idle wake in a jail | Does the chosen wake start a turn? |
| Arrival while busy | When does the agent see the hint? |
| Turn identity | Is there a turn ID? Is it new after a rewind or fork? |
| Main session | Can the adapter tell the user's session from background threads? Do those start MCP servers of their own? |
| Attachment replacement | What connects and disconnects at a switch? |
| Old adapter reconnecting | Can it be recognised? Does Codex reuse an old MCP server when the user switches back within 60 s? |
| Conversation switch | When is it reported, and where does a wake go before then? |
| Pending-mail notice | Can the adapter add one at turn start, and learn that the harness accepted it? |
| Nested session | Does blanking `POSTAL_SOCKET` in the agent's shell keep a nested harness from connecting? |
| Broker restart | Does the adapter reconnect without restarting the harness? |
| Broker starts late | Can a running jail reach a socket that was created after it started? |

**Socket isolation.** With two launches of one project, each in its own jail, neither can reach the other's socket, or stand-ins
for the human and admin sockets. Checked from jcl, jcx and jpi, because their mounts differ.

**Nested sessions in a jail** do not pass through the host launcher. The `jailed-<name>` sub-agent commands in
`~/flakes/agents/jailed-agents.nix` run the harness binary directly, and an agent may also run the bare binary. The trials test
blanking the variable in the shell that the agent's commands run in, which needs no wrapper.

**How the trials run.** In the real jails. Claude and Codex use the SL-001 scratch homes, mounted in. An agent drives every
session through zmx, with the cheapest models at their lowest effort (Haiku, Luna). The user logs in before the trials, logs out
after them, and rules on cells.

## Non-Goals

- The broker, database, CLI and production adapters. The probes are throwaway.
- The final socket protocol and launcher changes (step 3).
- pox, and launches started by an agent.
- Settling how a retired launch is detected (step 3).

## Summary

**Affected surface:** `spikes/`; `docs/harness-capabilities.md`; `docs/brief-v0.1.md`; evidence records; this slice's notes. Trials may need temporary, uncommitted jail mounts and
variables, as in SL-001. Committing anything to `~/flakes` is out of scope.

**Risks**
- Claude and Codex in a jail use a persisted home and a real login. Trials must not change the user's real configuration.
- Results depend on the harness version. Record versions, flags and confinement.
- Model use costs quota. Use the cheap models from SL-001.

**Assumptions**
- The jails for Claude and Codex (jcl, jcx) accept a temporary project mount as jpi did. Read in the source, not built.
- An agent can drive a jailed session through zmx. Checked first; if it fails, the user decides how to continue.

**Done when** every cell for all three harnesses has a result and an evidence record, the user has ruled on each unsupported or
blocking cell, and the step 2 questions in `docs/brief-v0.1.md` §10 are answered there.

## Follow-Ups

- Step 3, launches and attachments. It depends on the results for attachment replacement, old adapters and late start.
- Return to the v0.1 scope if a cell is release-blocking.
