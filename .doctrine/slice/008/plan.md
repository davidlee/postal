# Plan SL-008: rallies

`plan.toml` has the phases and their criteria. `commitment-ledger.toml` quotes each commitment of the locked design (run
dr-01a29b57, revision 77, commit a67a176) beside the criteria that meet it. No design-review finding was routed to the plan
(RV-041, RV-042 and RV-043 carry no `route`), so the ledger has no review rows. This file explains the order.

## Overview

```mermaid
flowchart TD
  subgraph store ["store and wire"]
    P1["1 storage: migration 6,<br/>rally view, suite :rally"]
    P2["2 protocol: seven requests,<br/>both languages"]
  end
  subgraph core ["pure core"]
    P3["3 rally.lisp: open, passes,<br/>notices, answers, ends"]
    P4["4 rally.lisp: dropped ball,<br/>tick, stop attempts, interrupts"]
    P5["5 mail.lisp, decide.lisp:<br/>rally mail, decide-rally"]
  end
  subgraph broker ["broker"]
    P6["6 process runner,<br/>referee registry"]
    P7["7 requests, mail, tick<br/>over the store"]
    P8["8 referee runs,<br/>claims, restart"]
    P9["9 rally-show, notice views,<br/>tail events"]
  end
  subgraph ts ["TypeScript"]
    P10["10 tools, inbox text, CLI"]
    P11["11 hooks: stop guard,<br/>interrupt"]
    P12["12 doctrine-rv referee"]
    P13["13 launcher: jj roots"]
  end
  P1 --> P2
  P1 --> P3
  P3 --> P4
  P4 --> P5
  P2 --> P5
  P5 --> P7
  P6 --> P8
  P7 --> P8
  P7 --> P9
  P2 --> P10
  P2 --> P11
  P8 & P9 & P10 & P11 & P12 --> P14["14 end to end,<br/>documents, budget"]
  P13 & P14 --> P15["15 the host,<br/>the real run"]
```

An arrow means "needs". The order of work is the order in `plan.toml`, 1 to 15. PHASE-06, PHASE-12 and PHASE-13 need nothing
earlier in this slice; PHASE-10 and PHASE-11 need only PHASE-02. They are the candidates to run beside the broker phases.

## Why this order

- **Store and wire first (1, 2),** as in SL-005 to SL-007. Migration 6, the facts and the reads are tested directly; the protocol is
  tested by shared examples in both languages. Neither changes behaviour. Phase 1 also opens the suite `:rally`, so the gate's time
  with a sixth broker suite is known before any rally logic exists. It puts the rally view's structures in the new `rally.lisp`
  because the store's reads build them, and the `read-inbox` branch for the two notice kinds because a stored notice of a new kind
  would otherwise fall into the stranded-notice branch (`store.lisp:378–411`, RV-042 F-26).
- **The interim refusal.** From phase 2 the broker parses the seven new types, but their handlers land in phases 7 and 9. Until
  then the dispatch answers them `unknown-type`, connection open, never `internal`; each later phase removes the refusals of the
  types it serves (PHASE-02/EX-4).
- **The pure core in three steps (3, 4, 5).** `rally.lisp` is the slice's heart and is tested in milliseconds with views built in
  the test. Phase 3 has the rules that do not depend on time; phase 4 the ones that do (ages are numbers) and the stop guard's
  broker half; phase 5 connects them to the existing entry points: rally mail in `mail.lisp`, the launch requests and retirement in
  `decide`, and the new `decide-rally`. Each rule is written once and reached from both ways in (§4).
- **The runner apart (6).** Moving the notifier's process code and widening it is a refactor with its own risk (pipes, groups,
  reaping) and needs nothing else of this slice; the notifier's existing tests prove the move.
- **Over the store, then the referee (7, 8).** Phase 7 serves every request and runs the tick with the referee effect a no-op, so
  the rally without a referee works end to end over the database and every wake rule (RV-042 F-10, F-19) is proved without
  threads. Phase 8 adds the runs, claims and restart, the riskiest broker change, with a stub referee script.
- **Views after the facts exist (9).** `rally-show`, the notice kinds in `thread`, `queues` and `tail` history, and the rally
  events read what phases 7 and 8 store.
- **TypeScript (10 to 13).** Tools, inbox text and the CLI need the protocol only; the hooks too, against the stub broker. The
  doctrine referee and the launcher are independent.
- **End to end and documents (14),** then **the host (15),** which changes the user's broker unit and so asks first.

## RV-042's witnesses

Design §10 names a witness for RV-042 F-1 to F-33 (F-25 is `status` unchanged). Each is a VT row whose keywords include
`RV-042 F-n`: the test author writes that citation beside the test, so `doctrine slice verify-vt` finds each witness. A finding
witnessed both in the pure core and over the store has a VT row in each phase.

| Finding | Pure core | Over the store or a process |
|---|---|---|
| F-1 | PHASE-04/VT-5 | PHASE-08/VT-4 |
| F-2, F-8 | PHASE-04/VT-1 | PHASE-07/VT-3 |
| F-3 | PHASE-03/VT-2, PHASE-04/VT-3 | — |
| F-4 | PHASE-04/VT-2 | — |
| F-5, F-20 | PHASE-05/VT-1 | PHASE-07/VT-1 (F-20) |
| F-6, F-7 | PHASE-03/VT-1 | PHASE-01/VT-1 (F-6's index) |
| F-9 | PHASE-03/VT-3 | — |
| F-10, F-19 | PHASE-04/VT-6 (F-19) | PHASE-07/VT-2 |
| F-11 | PHASE-04/VT-4 | PHASE-08/VT-3 |
| F-12 | — | PHASE-08/VT-1 |
| F-13 | PHASE-03/VT-3, PHASE-05/VT-4 | PHASE-07/VT-4 |
| F-14 | PHASE-03/VT-6 | — |
| F-15 | PHASE-05/VT-3 | PHASE-07/VT-3 |
| F-16, F-17 | PHASE-04/VT-5 | PHASE-07/VT-4 (F-16) |
| F-18 | PHASE-04/VT-6 | PHASE-11/VT-3 |
| F-21 | — | PHASE-06/VT-2, PHASE-08/VT-2 |
| F-22 | PHASE-03/VT-4 (invalid UTF-8 is `bad-json`) | PHASE-06/VT-1 |
| F-23 | — | PHASE-11/VA-1 (shipped settings) |
| F-24 | PHASE-03/VT-6 (fresh close codes), PHASE-05/VT-2 (replay) | PHASE-07/VT-4 |
| F-25, F-26, F-27, F-28, F-33 | — | PHASE-09; F-26's store half PHASE-01/VT-4 |
| F-29, F-30 | — | PHASE-13/VT-1 |
| F-31 | — | PHASE-12/VT-1 |
| F-32 | — | PHASE-14/VT-1 |

## The gate's time

28 of 30 s on 2026-12-22 (`test-broker` 23 s, the critical path), not the 23 s the design's §10 cites: the budget is tighter than
the design assumed. `:rally` runs beside the other suites; parallel parts still share the machine. The time is recorded at every
phase; over 30 s at any phase goes to `/consult` with the user before the next phase, and no test is dropped to meet it. PHASE-01
(suite opened), PHASE-07 and PHASE-08 (the heaviest broker phases, real referee processes at a 0.5 s limit) are where it is most
likely to move. The end-to-end rally test may leave the gate only for a named recipe that is a required check before close
(PHASE-14/EX-2, RV-042 F-32).

## Readings of the design recorded at planning

- **Hook timeouts.** §11's code-impact row gives one 5 s timeout for the `Stop` and `Interrupt` entries; §7 gives `Stop` 5 s and
  `Interrupt` 2 s, inside Codex's 1–3 s for that event (RV-042 F-23). PHASE-11/EX-4 follows §7; the ledger records a variance.
- **The runner's caps.** §5's docstring says the runner keeps draining "past those caps"; its Bounded faults bullet says more than
  64 KiB of stdout is `:too-long` with the group killed at once. Read together: draining continues past stderr's 200-character
  head; stdout's cap ends the run. PHASE-06/EX-1 says so.
- **Test placement.** §10 names `broker/t/rally-test.lisp` for the store layer. The runner's tests go to their own
  `broker/t/process-runner-test.lisp` (PHASE-06), beside `notifier-test.lisp`, in a parallel suite named in the phase sheet.
- **The three stop limits nest:** the hook polls up to 3 s inside its own 4 s process limit inside the harness's 5 s hook timeout;
  the broker's tick records an attempt still unresolved 5 s after it began as allowed (PHASE-04/EX-4, PHASE-11/EX-2).

## Open items carried

- **RV-041 is not concluded.** Its nine findings are answered but not verified, and its status is `active` (await raiser), though
  `notes.md` says concluded. F-7 (stale framing in the scope and DEC-045) is refreshed at close-out as design §11 says. Its
  verification is the user's or its raiser's act; this plan does not depend on it.
- **inq-20** (does a `Stop`-hook continuation start a new turn ID, and so reset the send cap) and **DEC-056's early handover**: the
  real run records both (PHASE-15/EX-3). DEC-057 makes the design independent of the first.
- **Tuning** (DEC-059's nudge spacing, stall clock and refusal budget) is the user's, after watching real rallies.
- **The research baseline** reports drift (the scope changed and the design was added since research). The design supersedes the
  research's open questions; no research section is load-bearing for a criterion here.
- **Records at reconcile:** DEC-038 and DEC-040 extended by DEC-063; RSK-001 amended; the scope's Risks section and DEC-045's
  wording (RV-041 F-7).
