# Plan SL-006: wakes and send cap

`plan.toml` has the phases and their criteria. `commitment-ledger.toml` quotes each commitment of the locked design (run revision
40) beside the criteria that meet it. The user waived the formal design review (RV-033), so the ledger has no review rows. This file
explains the order.

## Overview

```mermaid
flowchart TD
  P1["1 probes:<br/>pi's details, jailed Claude"]
  subgraph stub ["broker and stub harnesses"]
    P2["2 storage, RSK-003"] --> P4["4 pure wake rules"]
    P3["3 protocol"] --> P4
    P3 --> P5["5 outbox and pipe,<br/>suite :wakes"]
    P4 --> P6["6 what wakes, seeing"]
    P5 --> P6
    P6 --> P7["7 turns, notices, cap"]
    P7 --> P8["8 the check sends hints"]
    P3 --> P9["9 client: waker,<br/>turn reports"]
    P8 --> P10["10 end to end,<br/>documents"]
    P9 --> P10
  end
  P10 ==>|"place to split"| P11
  subgraph real ["real adapters"]
    P11["11 the words, the hook"] --> P12["12 Claude and Codex wakers"]
    P11 --> P13["13 pi"]
    P12 --> P14["14 tool descriptions, guides"]
    P13 --> P14
  end
  P1 -. "EX-2" .-> P12
  P1 -. "EX-1" .-> P13
  P14 --> P15["15 install,<br/>six pairings"]
```

A solid arrow means "needs". A dotted arrow means that the phase needs that probe's result, or a `/consult` outcome if the result is
negative. The order of work is the order in `plan.toml`, 1 to 15.

## Why this order

- **Probes first (1).** Both assumptions carry adapter code, and a negative result changes the design. Known early, it costs least. They edit
  no source, and the broker phases do not wait for them. The probe of pi can run beside 2 and 3. That of Claude runs while no other phase is in progress,
  because its temporary edit of `flake.nix` keeps every other postal jail from starting. A harness can be updated before its adapter is
  built, so 12 and 13 check the version again.
- **Writers before rules (2, 3, then 4).** As in SL-005: one phase is SQL and fact writers, one is the wire in both languages, and the
  core needs both. The writers accept the new facts and keys before anything gives them, so the gate stays green in between.
- **The rules before their users (4).** `core/wakes.lisp` is pure and has no caller yet. All limits of time are tested here, on ages as plain numbers.
- **The outbox by itself (5).** It is the riskiest change to code that works: a new wait and a pipe in the thread rule of every connection.
  It can be tested with a hand-made message, without any rule about wakes. It also opens the suite `:wakes`, so the gate is measured early.
- **The broker in three steps (6, 7, 8).** First what a request stores and what a read settles, then turns and the cap, and dispatch last.
  After 6 and 7 wakes are stored as `waiting` and nobody sends them, which is a consistent state. Dispatch comes last because
  its fault tests need seeing, turns and the outbox.
- **The client (9) needs only the protocol.** Its tests use a fake broker. It follows 8 because one writer at a time is simpler.
- **End to end (10)** joins both halves with stub harnesses, and closes the part.
- **The words and the hook (11) before the wakers (12, 13),** because the hint is one of the words, and pi uses the notice too.
- **Tool descriptions after all adapters (14).** "It wakes the recipient" is only true then.
- **The host last (15).** It changes the user's broker and homes, so it asks first.

## The place to split

The slice stays whole (the user, 2026-12-21). If it has to be split, it is after PHASE-10, and PHASE-10/EX-6 keeps that place clean:

- No shipped adapter has a waker, and the shipped hook and pi extension report no turn. So this broker and launcher can be installed
  alone: nobody is woken, no cap applies, and the tools' descriptions are still true.
- The documents of the part are written, and say what holds then: the brief, the suite, a cap that is stored and not yet applied, and going back
  from migration `0003`.
- Every row of the design's faults table passes. That is the scope's "done when" for the stub harnesses.

PHASE-11 to PHASE-15 would then be the second slice. PHASE-01's records would go with it.

## The four assumptions

| Assumption | Tested in | If it is wrong |
|---|---|---|
| pi keeps `details` on a message that `before_agent_start` returns | PHASE-01/EX-1 | `/consult` before PHASE-13: another way to know the notice in `context` |
| A jailed Claude of the current version wakes | PHASE-01/EX-2 | `/consult` before PHASE-12: the development channel also works (EVD-010), but needs a warning accepted by hand |
| The gate stays under 30 s with `:wakes` | PHASE-05/EX-5 when the suite is added, PHASE-08/EX-6 when it is full. Baseline 23 s on 2026-12-21; `test-broker` is the longest part with 20 s. | `/consult` before the next phase. No test is dropped to meet it. |
| Agents respond well to the hint's last sentence | PHASE-15/EX-3, on each model | The user decides about the softer ending of DEC-032. It is one constant in `client/notice-text.ts`. |

Two more assumptions of the design are tested on the way: Claude closes its inbox socket after a good post (PHASE-01/EX-2), and the hook makes
its two exchanges within 1 s (PHASE-11/EX-4). That `codex queue` with exit code 1 has queued nothing is accepted and not tested further.

## Choices made here, within the design

- **The second new end-to-end test.** Design §8 says that two are new and names one, "a waiting wake is sent after a restart". The other is the
  exchange of design §1's diagram between two stub harnesses.
- **RSK-003 goes into the first broker phase (2).** It is small, and every later test then runs with a log that keeps no mail. PHASE-06 shows it once
  more over the whole path.
- **The outbox has a test file of its own,** `broker/t/outbox-test.lisp`, in the suite `:wakes`. The tests of the rules are in `broker/t/wakes-test.lisp`.
- **A bad `send_cap` in a registration makes the file bad,** as any other bad field does. The launcher never writes one.
- **The launcher's cap is beside the broker's (7):** one field with the same limits, once in each language. It needs no real adapter.
- **`docs/development.md` and `docs/install.md` change twice,** each time with the behaviour they describe, so the guides are true at the place to split.

## Not in a phase

- **IMP-003 and IMP-004** stay out, as the scope says.
- **RSK-001** stays an accepted risk (DEC-032). Only the hint's warning is built.
- **The research advisory** reports drift in `slice-006.md` and `design.md` only, no source file. The research was not restamped.

## Risks

| Risk | Where it is met |
|---|---|
| A probe fails | PHASE-01/EX-3; EN-2 of PHASE-12 and PHASE-13 |
| The wait on two descriptors breaks a connection that works today | PHASE-05 alone, with the whole of `test-broker` as its control |
| The gate outgrows 30 s | Measured in 5 and 8; tests move times in the database and never wait for a limit |
| A message is read (3) before the broker handles it (7, 8) | PHASE-03/EX-5: no test sends one over a socket until then |
| Claude's undocumented message format changes and fails without a sign | The version check in PHASE-12/EN-2; the list of real-harness checks in PHASE-14/EX-3 |
| Agents refuse ordinary requests because of the hint | PHASE-15/EX-3 |
| An older broker refuses the database after `0003` | PHASE-10/EX-5 tries and documents the way back; PHASE-15 takes the broker first |
