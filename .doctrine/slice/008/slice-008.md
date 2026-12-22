# Rallies: a broker-owned turn between two agents, with an optional referee

## User Impact

Two agents can run a back-and-forth the human asked for, such as an adversarial review, through to its end with no human nudging. The broker knows whose turn it is
and wakes that agent. With a doctrine review ledger (RV) as referee, the rally ends exactly when the reviewer concludes the review. Today the second reply in any
exchange is quiet (Q16), so these loops stall with both agents waiting (ISS-005: 4½ minutes on RV-037, ended by the human typing into both panes).

## Context

Origin: IDE-002 (the shape and its reasons), ISS-005 (the stall, with the broker journal). Discussed with the human on 2026-12-22.

```
           postal broker                       referee command              doctrine
 ┌──────────────────────────────┐   ask    ┌─────────────────────┐  exec  ┌──────────────────┐
 │ rally R                      │ ───────▶ │ doctrine-rv         │ ─────▶ │ doctrine show    │
 │  parties (bound at open)     │          │ in:  ref=RV-037     │        │  RV-037 --json   │
 │  referee: doctrine-rv RV-037 │ ◀─────── │ out: {turn, over,   │ ◀───── │                  │
 │  rounds 7/20                 │  answer  │       parties}      │        └──────────────────┘
 └──────────────────────────────┘          └─────────────────────┘
```

| Piece | State | Source |
|---|---|---|
| Reply wake rule | Only the first reply to a delivery that is not a reply wakes (Q16). | `broker/core/mail.lisp` `reply-wakes-p`; `docs/brief-full.md` Q16 |
| Wakes | One per delivery: a wake exists to get mail seen. Nothing wakes an agent that has no mail. | `broker/core/wakes.lisp` |
| Turn signal | The hook runs on `SessionStart` and `UserPromptSubmit`: the broker sees a turn start, **not its end**. | `hook/postal-hook.ts` |
| Processes | The broker already runs child processes (the notifier in SL-007's design). | `broker/processes.lisp` |
| Doctrine read | `doctrine show RV-NNN --json` gives `awaiting` (`raiser`/`responder`/`none`), `concluded`, `raiser`, `responder`. Declared one read shape in doctrine SPEC-032; external stability requested in doctrine IMP-538. | `~/dev/doctrine/src/review_ledger/derive.rs:56` |
| Identity | A ledger can name the wrong session (RV-037 names `orrery.54` for postal.15, ISS-004). Names are reused after a launch retires. | ISS-004 |

## Scope & Objectives

Agreed with the human (2026-12-22):

1. **Rally in the broker.** An agent opens a rally with one other party. The broker stores it: parties, whose turn, rounds, limit, state, optional referee. Any agent
   may open one. It shows in `postal rally show`.
2. **Turn-driven wakes.** Inside a rally the turn decides who is woken, not the message type: Q16 does not apply to rally mail. When the turn passes to a party, that
   party is woken even with no mail of its own waiting.
3. **Ending.** A rally ends when the referee says it is over, on a closing message from either party, when the human stops it, or at the round limit: 20 round trips
   by default, and the opener may ask for fewer.
4. **No referee.** The turn passes on each rally message.
5. **Referee contract.** A referee is a command the human defines in the broker's config, picked by agents by name (`doctrine-rv`) with a reference (`RV-037`). It runs
   in the opener's worktree (DEC-055) with a timeout. The reference is passed as an argument, never through a shell. It prints `{turn, over, parties}` as JSON.
   Agents never supply a command.
6. **Binding at open.** The opener names its own and the other party's role label; the broker binds the referee's labels to the two launches, fixes them for the rally's life, and refuses to open on a mismatch (DEC-049).
7. **Dropped ball.** Prevent it: an end-of-turn hook refuses to let the party holding the turn stop, and continues it with fixed broker words (Claude and
   Codex `Stop`, pi `agent_before_settle`; the human's idea, 2026-12-22). Backstop: a party that holds the turn and goes idle anyway (Esc, hook failure) is woken
   again with a nudge, a bounded number of times.
8. **The doctrine adapter.** A small command mapping `doctrine show --json` to the contract, shipped with postal (not linked into the broker).
9. **Tool and protocol surface.** Open, close and show a rally from the adapters' tools; tool descriptions say what wakes whom inside a rally.

## Non-Goals

- **Ordinary mail.** Q16 stays. ISS-005's clearer reply-result text ships separately.
- **Push from doctrine.** No hook after a review action; postal asks.
- **More than two parties**, and rallies across projects.
- **The operator agent** (IDE-001). This slice gives it a stall signal; it does not build it.
- **Fixing ISS-004.** The binding check guards against it.
- **Changes to doctrine.** IMP-538 is doctrine's own work.

## Affected surface (coarse)

`broker/core/` (mail, wakes, protocol, decide), `broker/` (store, broker, processes), `broker/migrations/`, `client/` (tools, protocol), `hook/`, `harness/`, `mcp/`,
`protocol/examples/`, `docs/`, `tests/`; `launcher/` (jj workspace roots, DEC-055), `referee/` and `flake.nix` (the doctrine adapter, DEC-056).

Design decisions: DEC-043 to DEC-060 (design run dr-01a29b57). Split out: IDE-003 (referee config file), IMP-006 (context size and threshold).

## Risks, assumptions, open questions

- **Turn end is not observed (open, for research).** "Ask the referee at turn end" assumed the broker sees turn ends. It does not. Candidates: a `Stop` hook per harness
  (support in Claude, Codex and pi to be checked); or ask at each turn start, rally message and acknowledgement, plus a slow timer for a dropped ball. A wake sent to a
  busy agent is held by its harness until it is idle (to confirm), which would make timer-based checks safe.
- **Waking without mail (open, for design).** Wakes are per delivery. Likely shape: the broker delivers a rally notice ("your turn in rally R") and wakes for it, like
  the stranded notice. Keeps one wake path.
- **Send cap.** Does rally mail count against the cap of 3 per turn? A review turn can answer several findings in one message, so probably as today.
- **Jail (RSK-001). Decided by the human, 2026-12-22: downwards only.** An unjailed agent may open a rally with a jailed one. A jailed agent may not open
  one with an unjailed one: the broker refuses. Once an unjailed agent has opened a rally, the jailed party's turns wake it, up to the round limit; the opener
  accepted that by opening. Recorded on RSK-001.
- **Order. Decided by the human, 2026-12-22:** SL-007 is a hard prerequisite (human socket for stopping a rally; the notifier's child-process runner).
- **Token cost (RSK-004).** Every rally turn and nudge is a wake. Waking a large session after its prompt cache expired re-sends its whole context at
  full price. Rallies multiply this; design must weigh a context threshold at open, or holding nudges after the cache window.
- **Referee failure.** Timeout, bad JSON, non-zero exit: the rally must not spin. Likely: hold the turn, record a fault, show it in status.
- **Overlap with SL-007** (Human CLI, at `plan`). Both change the protocol and status output. Assumed: SL-007 lands first; rallies then show in its `tail`/`thread`.
- **Doctrine contract.** The adapter breaks silently if doctrine renames a field, until IMP-538 is done. A contract test on the postal side covers the adapter's
  mapping.

## Verification / closure intent

- The RV-037 sequence replayed end to end with two test launches and a stub referee: no stall, the rally ends when the stub reports `over`.
- Each ending (referee, closing message, human stop, round limit) and each referee failure has a test.
- Binding: a referee whose parties differ from the declared role labels, or that answers over, is refused at open (DEC-049).
- A real run: a doctrine review between a Claude and a Codex session completes with no human input after the opening prompt.

## Summary

The broker owns the rally and its turn. A referee, chosen by name and defined by the human, owns the score. Doctrine's review ledger is the first referee, read
through `doctrine show --json`, with no coupling in either direction.

## Follow-Ups

- ISS-005: clearer reply-result text for ordinary mail.
- IDE-001: operator agent, using the rally's dropped-ball signal.
- doctrine IMP-538: declare the review JSON fields a stable contract.
