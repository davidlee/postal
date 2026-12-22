# Plan SL-007: human CLI

`plan.toml` has the phases and their criteria. `commitment-ledger.toml` quotes each commitment of the locked design (run revision
51) beside the criteria that meet it, with rows for RV-038 F-4 and F-5, the two design-review findings routed to `control`. This
file explains the order.

## Overview

```mermaid
flowchart TD
  subgraph wire ["writers and the wire"]
    P1["1 storage: migration 5,<br/>reads, suite :human"]
    P2["2 protocol: roles,<br/>new requests, event"]
  end
  subgraph core ["pure core"]
    P3["3 the human as caller,<br/>names, prefixes"]
    P4["4 notification text,<br/>notify effect, decide-cap"]
  end
  subgraph broker ["broker"]
    P5["5 owners, two sockets,<br/>human requests"]
    P6["6 admin cap"]
    P7["7 notifier"]
    P8["8 queues, thread"]
    P9["9 tail stream"]
  end
  subgraph ts ["TypeScript"]
    P10["10 connectClient"]
    P11["11 CLI: commands"]
    P12["12 CLI: tail"]
  end
  P1 --> P3
  P2 --> P3
  P3 --> P4
  P4 --> P5
  P5 --> P6
  P4 --> P7
  P5 --> P8
  P8 --> P9
  P2 --> P10
  P10 --> P11
  P11 --> P12
  P6 & P7 & P9 & P12 --> P13["13 packaging, e2e,<br/>documents"]
  P13 --> P14["14 the host,<br/>checks by hand"]
```

An arrow means "needs". The order of work is the order in `plan.toml`, 1 to 14.

## Why this order

- **Writers and the wire first (1, 2),** as in SL-005 and SL-006. Migration 5 and the store's reads are tested directly; the
  protocol is tested by shared examples in both languages. Neither changes behaviour, so the gate stays green. Phase 1 also opens
  the suite `:human`, so the gate's time with a fifth broker suite is known before any test is written for it.
- **The pure core next (3, 4).** The human as a caller, the resolution rules, the notification text and `decide-cap` need only
  `stored-launch` and the reads' shapes. Phase 3 retires `human-unavailable`: from then on an agent's mail to `human` is accepted
  over the existing launch socket, which the store of phase 1 allows. Phase 4 adds the `:notify` effect and, in the same phase,
  the broker's no-op clause for it, so that no commit between them can end a sender's connection (RV-038 F-9).
- **The broker by socket (5, 6).** Phase 5 is the largest: owner keying in the socket server, the two listeners, the hellos, the
  `commit-change` extraction and the human's six mail requests. They are one phase because the human socket has nothing to serve
  without the requests, and an interim refusal would be code written to be deleted. The admin socket's `cap` follows alone,
  because it goes through `change-launch`, not `change-as-human`.
- **The notifier (7)** needs only phase 4's effect. It can run beside 5 and 6.
- **The views before the stream (8, 9).** `queues` and `thread` introduce `read-under-lock`, which `tail`'s history also uses.
  `tail` is the riskiest broker change: the first stream, a publish step inside `commit-change`, and a bound in the socket
  server. It comes last among broker phases so that every fact it shows already exists. Nothing else depends on it, so it could
  still leave as a chore of its own (the user, 2026-12-22) without touching another phase.
- **The TypeScript side (10–12)** needs only the protocol of phase 2; its tests use `FakeBroker` and spawned processes. It can
  run beside the broker phases. `tail` in the CLI is its own phase, for the same reason as in the broker.
- **End to end and documents (13),** then **the host (14),** which changes the user's broker and database and so asks first.

## RV-038 F-4 and F-5 on the phases

Each finding's response names the incorrect implementation that its tests must reject. They sit on the earliest phase that can
reject it, and again where the real path exists.

| Finding | Incorrect candidate | Rejected by |
|---|---|---|
| F-4 | a human `send` that resolves a name with `read-name-holder` (`limit 1`) and silently picks one of two live holders | PHASE-05/EX-4: two live holders in two projects, `ambiguous-name` with both IDs and no message stored. The core rule alone (PHASE-03/EX-4) cannot reject it, because the core is given the reads. |
| F-4 | a `wrong-socket` that closes the connection | PHASE-02/EX-2 (the code's close flag), PHASE-05/EX-2 (the next request on the same real connection is answered) |
| F-4 | a hello whose role does not match the socket, accepted | PHASE-02/EX-1, PHASE-05/EX-2 |
| F-5 | `notify-arguments` without the `--` terminator | PHASE-04/EX-2 (a title and body beginning `-u low` stay after `--`), PHASE-07/EX-3 (the recorded argv is exactly `-u critical -a postal -- TITLE BODY`) |
| F-5 | a setting reader that accepts a relative `POSTAL_NOTIFY` | PHASE-07/EX-2 (the broker stops at start) |

postal.14's ask, an oversized list of live agents beside the 500 retired launches, is PHASE-05/EX-6.

## The gate's time

23 of 30 s on 2026-12-22, `test-broker` (19 s) the critical path. Every new broker test goes to `:human`, which runs beside the
other suites (inq-11, POL-001). The time is recorded at PHASE-01 (suite opened), PHASE-05 and PHASE-09 (the heaviest broker
phases) and PHASE-13. Over 30 s at any of them goes to `/consult` with the user before the next phase; no test is dropped to meet it.

## Open items carried

- **ASM-001**, held: escaping starts as designed; PHASE-14/EX-4 notes what use shows, and changes stay in `oneLine` and
  `notification-text`.
- **DEC-040's wording** ("published with the effects") against §5's "after the commit, before the lock is released": the user has
  not ruled. The design's refinement note stands and PHASE-09 builds §5. It affects no criterion. The REV at reconcile can settle it.
- **ISS-004** (a pre-spawned Claude session took a launch's identity) is not in this slice's scope. It bears on PHASE-14's real
  agents only as a thing to watch for.
- **Revisions at reconcile:** brief §4, §5, §6 and DEC-031 (§9's documents list).
- **zsh `fpath`:** checked at PHASE-14; the one `~/flakes` change that may be needed.
