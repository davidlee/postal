# Rallies: a broker-owned turn between two agents, with an optional referee

## User Impact

Two agents can run a back-and-forth the human asked for, such as an adversarial review, through to its end with no human nudging. The broker knows whose turn it is
and wakes that agent. With a doctrine review ledger (RV) as referee, the rally ends exactly when the reviewer concludes the review. Today the second reply in any
exchange is quiet (Q16), so these loops stall with both agents waiting (ISS-005: 4½ minutes on RV-037, ended by the human typing into both panes).

As delivered: postal needs no nudging. A woken agent still acts only on the authority its user gave it, and in the real refereed run each party asked its user once
(PHASE-15, variance C-539). How a user grants that authority in advance is IDE-004.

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
| Processes | The broker already runs child processes: SL-007's notifier. | `broker/notifier.lisp` |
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

`broker/core/` (mail, wakes, protocol, decide, a new rally module), `broker/` (store, broker, a process runner taken from the notifier), `broker/migrations/`, `client/` (tools, protocol), `hook/`, `harness/`, `mcp/`,
`protocol/examples/`, `docs/`, `tests/`; `launcher/` (jj workspace roots, DEC-055), `referee/` and `flake.nix` (the doctrine adapter, DEC-056).

Design decisions: DEC-043 to DEC-063 (design run dr-01a29b57); the design is `design.md`. Split out: IDE-003 (referee config file), IMP-006 (context size and threshold).

## Risks, assumptions, open questions

Settled by the design (each line names where):

- **Turn end.** The broker does not see a turn end. An end-of-turn hook polls `stop-check` and blocks the holder's stop (DEC-058); a
  timer asks the referee and finds a dropped ball (DEC-048, DEC-059).
- **Waking without mail.** A turn pass delivers a turn notice and wakes for it on the existing wake path (DEC-051).
- **Send cap.** Rally mail counts as today, except the message that passes the turn (DEC-057).
- **Jail (RSK-001).** Downwards only, as the human decided (DEC-046).
- **Order.** SL-007 first; it landed, and this slice built on its code: the human socket, `tail`, and the notifier's process routine
  (DEC-045).
- **Referee failure.** A fault holds the turn and is retried; three in a row end the rally as faulted (DEC-053).
- **Party gone or restarted.** The rally ends as party-gone; after a broker restart every live rally is asked again (DEC-061).
- **Doctrine contract.** A contract test on recorded `doctrine show --json` output, plus a check against the installed doctrine
  (DEC-056).

Still open:

- **Token cost (RSK-004).** Every turn and nudge is a wake, and a wake after the prompt cache expired re-sends the whole context. v1 has
  no context threshold; it shows each party's time since its last turn start (DEC-060). Thresholds are IMP-006.
- **Tuning.** Nudge spacing, the stall clock and the refusal budget are first guesses (DEC-059); the human expects to tune them after
  watching real rallies.
- **One live rally per launch** is a v1 limit (DEC-050), not a principle.
- **Gate budget (POL-001).** Measured at the end: 29–31 s of 30, `test-broker` the critical path; the end-to-end rally tests are in
  the gate (`test-e2e`). Headroom is CHR-011.
- **Authority to act on a turn (IDE-004).** A woken party may decline to act on a peer's brief; the rally then waits on its user, not
  on postal (PHASE-15).
- **Known design gaps** found in the real run's review: a stop attempt across binding or pause can cost one nudge (ISS-011); a rally
  that ends while binding gives the other party an end notice as its first word (ISS-012).

## Verification / closure intent

- The RV-037 sequence replayed end to end with two test launches and a stub referee: no stall, the rally ends when the stub reports `over`.
- Each ending (referee, closing message, human stop, round limit) and each referee failure has a test.
- Binding: a referee whose parties differ from the declared role labels, or that answers over, is refused at open (DEC-049).
- The witnesses in design §10, including those named for review findings RV-041 and RV-042.
- A real run: a doctrine review between a Claude and a Codex session completes with no human input after the opening prompt.

## Summary

The broker owns the rally and its turn. A referee, chosen by name and defined by the human, owns the score. Doctrine's review ledger is the first referee, read
through `doctrine show --json`, with no coupling in either direction.

## Follow-Ups

- ISS-005: clearer reply-result text for ordinary mail.
- IDE-001: operator agent, using the rally's dropped-ball signal.
- doctrine IMP-538: declare the review JSON fields a stable contract.
