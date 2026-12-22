# Plan SL-008: rallies

`plan.toml` has the phases and their criteria. `commitment-ledger.toml` quotes each commitment of the locked design (run
dr-01a29b57, revision 77, commit a67a176) beside the criteria that meet it. No design-review finding was routed to the plan
(RV-041, RV-042 and RV-043 carry no `route`), so the ledger has no review rows. This file explains the order.

The plan review (RV-044 commitments, RV-045 sequencing, RV-046 seams) split two broker phases: PHASE-16 came out of PHASE-07 and
PHASE-17 out of PHASE-08 (RV-045 F-24). PHASE-07 and PHASE-08 keep the criterion ids of their surviving criteria; a criterion that
moved says where it went, and new criteria take new ids (RV-045 F-30).

**Re-sequenced for a trial (human, 2026-12-23).** Rallies without a referee come first and are trialled on the host before any
referee work, so that the remaining phases, and the design decisions they rest on, are reviewed with the experience of real use.
Ids are never renumbered, so the order of work is the order in `plan.toml`:

  1–7, 16, 9, 10, 11, 13, **18**, 8, 17, 12, 14, 15

- **Milestone (after 13):** rallies without a referee work end to end — broker, tick, `rally-show` and `tail`, tools and CLI, the
  stop guard and interrupt hooks, the launcher's jj roots — proved by PHASE-13/EX-5's end-to-end test with the real hook process.
- **Stop (18):** PHASE-18 installs that build on the host with consent (schema 6, no referee registered, hooks in the session homes),
  with the launcher, CLI and session-home MCP and hook source at the same revision, runs a real rally between a Claude and a Codex
  session with a refused `Stop` in each, records inq-20, and ends with the user's review of the remaining work
  written in `notes.md`. Its consent entry criterion halts an unattended run. PHASE-18/EX-4 meets no design commitment: it is scope
  by the user's direction, not an extraction gap.
- **After the review:** PHASE-08/EN-2 and PHASE-12/EN-1 read that outcome; no referee work, the adapter included, starts before it. The referee work (8, 17, 12), the end to end with a referee (14) and
  the real referee run (15) proceed as planned, or after the plan or the design is revised. Phase 6 (runner and registry) stays
  early: phase 7 needs the registry, and the notifier cutover is independent.
- **Cost of the re-sequence:** one phase (18) and one exit criterion (PHASE-13/EX-5); the no-op referee effect stays in place
  through phases 9 to 13, already green. PHASE-09 renders fault events from stored facts, not real runs. PHASE-15 shrinks to the
  referee's registration and the real referee run.

Criteria moved by the split, old id (at f8348f9) to new (RV-045 F-30):

| Old | New |
|---|---|
| PHASE-07/EX-2 (wake stand-down) | PHASE-16/EX-2 |
| PHASE-07/EX-3 (tick execution) | PHASE-16/EX-1 |
| PHASE-07/EX-5, dropped-ball scenarios | PHASE-16/EX-3 |
| PHASE-08/EX-3 (start-failed path) | PHASE-17/EX-2 |
| PHASE-08/EX-4 (restart and shutdown) | PHASE-17/EX-3; run cleanup PHASE-08/EX-9 |
| PHASE-08/EX-5 (fault matrix and timer) | PHASE-17/EX-1; binding and argv witnesses PHASE-08/EX-7; slow referee PHASE-08/EX-8 |

**Execution: serial, in plan order, not `/dispatch`.** Doctrine's dispatch projects phase refs in numeric id order
(`doctrine` `src/dispatch.rs`, reviewable phase refs), which would put PHASE-08's cut before PHASE-16's and PHASE-18's last. Run this slice with `/execute` (or a seat that drives phases serially in plan order) and do not use dispatch phase-ref
projection for it until the engine honours plan order (RV-045 F-26).

## Overview

```mermaid
flowchart TD
  subgraph A ["no-referee milestone"]
    P1["1 storage: migration 6,<br/>rally view, inbox entry, :rally"]
    P2["2 protocol: six types,<br/>typed readers, interim guard"]
    P3["3 rally.lisp: open, passes,<br/>notices, answers, ends"]
    P4["4 rally.lisp: dropped ball,<br/>tick, stop attempts, interrupts"]
    P5["5 mail.lisp, decide.lisp:<br/>rally mail, decide-rally"]
    P6["6 process runner,<br/>referee registry"]
    P7["7 requests, mail,<br/>retirement over the store"]
    P16["16 tick, wake lifecycle"]
    P9["9 rally-show, notice views,<br/>tail events"]
    P10["10 tools, inbox text, CLI"]
    P11["11 hooks: stop guard,<br/>interrupt"]
    P13["13 launcher jj roots,<br/>no-referee end to end"]
  end
  P18{{"18 STOP: host install,<br/>real rally, review"}}
  subgraph B ["referee"]
    P8["8 claims, referee run,<br/>binding, stop guard"]
    P17["17 faults, timer,<br/>restart, shutdown"]
    P12["12 doctrine-rv referee"]
    P14["14 end to end with a referee,<br/>documents"]
    P15["15 register doctrine-rv,<br/>the real referee run"]
  end
  P1 --> P2
  P1 --> P3
  P3 --> P4
  P2 --> P5
  P4 --> P5
  P1 --> P6
  P2 -. "merge before" .-> P6
  P5 --> P7
  P6 --> P7
  P7 --> P16
  P16 --> P9
  P2 --> P10
  P9 --> P10
  P2 --> P11
  P9 & P10 & P11 & P16 --> P13
  P13 --> P18
  P18 --> P8
  P16 --> P8
  P8 --> P17
  P1 -. "merge before" .-> P12
  P13 -. "merge before" .-> P12
  P18 --> P12
  P17 & P12 --> P14
  P14 --> P15
```

A solid arrow means "needs". A dotted arrow is a merge order: the two phases touch the same files (`broker/broker.lisp`,
`postal-broker.asd` and the `justfile` for 2 and 6; the `justfile` for 1 and 12; `flake.nix` for 13 and 12), so the later one
merges after the earlier, and the gate runs on the merged tree (RV-045 F-17). Each phase's entry criteria name the artifacts it uses, not only the phase (RV-045
F-1). The commitment ledger carries sparse `needs` edges only where a phase needs one artifact of another phase rather than all of
it (the registry needs the suite; `rally-open`'s dispatch needs the registry; the referee module needs the runner and the registry),
each with `gated_by` on the relying entry criterion.

Writing in parallel is possible for PHASE-06 (after 1), PHASE-11 (after 2) and PHASE-13's launcher part (any time); PHASE-12
starts only after PHASE-18's review (RV-045 F-38). Merging follows the order above. Run serially by default.

## Why this order

- **Store and wire first (1, 2),** as in SL-005 to SL-007. Phase 1 opens the suite `:rally`, so the gate's time with a sixth broker
  suite is known before any rally logic exists. It puts the rally view's structures in the new `rally.lisp` because the store's
  reads build them, and the inbox's third branch and its `entry-object` clause for the two notice kinds, because a stored notice of
  a new kind would otherwise fall into the stranded-notice branch (`store.lisp:378–411`) or the two-type serializer
  (`core/mail.lisp`, RV-042 F-26, RV-045 F-3).
- **The interim guard.** From phase 2 the broker parses the six new types, but their handlers land in phases 7 and 9. Until then an
  explicit post-parse guard answers them `unknown-type`, connection open, never `internal`, on every allowed socket and role; the
  same tests switch to success when each handler lands (PHASE-02/EX-4, RV-045 F-2).
- **Typed readers early.** Phase 2 also writes the typed answer readers that the tools and hooks use, against the shared examples;
  phases 5, 7 and 9 bind the same shapes to the real producers (RV-045 F-25).
- **The pure core in three steps (3, 4, 5).** Phase 3 has the rules that do not depend on time; phase 4 the ones that do (ages are
  numbers) and the stop guard's broker half; phase 5 connects them to the existing entry points: rally mail in `mail.lisp`, the
  launch requests and retirement in `decide`, and the new `decide-rally`. `rally.lisp` uses `wakes.lisp` for `see` and never
  `mail.lisp`, which calls it; the close with text takes the send rules' result from `mail.lisp` as an input (RV-045 F-4).
- **The runner apart (6).** Moving the notifier's process code and widening it is a refactor with its own risk (pipes, groups,
  reaping, signal identity) and needs only the suite of phase 1. The notifier's existing tests prove the move, including its
  `killed by signal` log line (RV-045 F-5).
- **Over the store in four steps (7, 16, then after the trial 8, 17).** Phase 7 serves every request with the referee effect a no-op, proved by a
  registered stub that must not run. Phase 16 adds the tick and every wake rule (RV-042 F-10, F-19) without threads. Phase 8 adds
  claims and the real run, switching phase 7's no-op witness to a real bind. Phase 17 adds the fault matrix, the timer, restart and
  shutdown. Each ends green, so a failure is found at a known-green boundary (RV-045 F-24).
- **Views after the tick (9),** fault events built from stored facts, with the event context read in the change's transaction
  (RV-045 F-12).
- **TypeScript (10, 11, 13).** Tools, inbox text and the CLI after phase 9, so the CLI renders the broker's real event and notice
  shapes; the hooks against the stub broker; the launcher independent of the broker, and the no-referee end to end last.
- **The trial (18),** then **the referee (8, 17, 12).**
- **End to end with a referee and documents (14),** then **the referee on the host (15).** PHASE-18 and PHASE-15 both change the
  user's broker unit, so each asks first; PHASE-18 also advances the schema and the session homes, and keeps a rollback.

## RV-042's witnesses

Design §10 names a witness for 27 of RV-042's 33 findings; the other six take their witness from the section that defines the behaviour: F-6 (one live rally per launch) from §10's opening case "busy (either side)", F-32 from §10's budget prose and launcher row, neither cited, F-23 from §7's hook timeouts, F-29 and F-30 from §9's jj refusals, F-31 from §11's file lists (RV-046). Each is a VT row whose keywords include `RV-042 F-n`: the test author writes
that citation beside the test, so `doctrine slice verify-vt` finds each witness. A finding witnessed both in the pure core and over
the store or a process has a VT row in each phase.

| Finding | Pure core | Over the store or a process |
|---|---|---|
| F-1 | PHASE-04/VT-5 | PHASE-08/VT-4 |
| F-2, F-8 | PHASE-04/VT-1 | PHASE-16/VT-2 |
| F-3 | PHASE-03/VT-2, PHASE-04/VT-3 | — |
| F-4 | PHASE-04/VT-2 | — |
| F-5, F-20 | PHASE-05/VT-1 | PHASE-07/VT-1 (F-20) |
| F-6 | PHASE-03/VT-1 | PHASE-01/VT-1 (the index) |
| F-7 | PHASE-03/VT-1 | — |
| F-9 | PHASE-03/VT-3 | — |
| F-10 | — | PHASE-16/VT-1, PHASE-08/VT-6 (a referee pass) |
| F-11 | PHASE-04/VT-4 | PHASE-17/VT-1 |
| F-12 | — | PHASE-08/VT-1 |
| F-13 | PHASE-03/VT-3, PHASE-05/VT-4 | PHASE-07/VT-4 |
| F-14 | PHASE-03/VT-6 | — |
| F-15 | PHASE-05/VT-3 | PHASE-16/VT-2 |
| F-16 | PHASE-04/VT-5 | PHASE-07/VT-4, PHASE-16/VT-2 |
| F-17 | PHASE-04/VT-5 | — |
| F-18 | PHASE-04/VT-5, PHASE-04/VT-6 | PHASE-07/VT-4, PHASE-11/VT-3 |
| F-19 | PHASE-04/VT-6 | PHASE-16/VT-1 |
| F-21 | — | PHASE-06/VT-2, PHASE-17/VT-2 |
| F-22 | PHASE-03/VT-4 (invalid UTF-8 is `bad-json`) | PHASE-06/VT-1 |
| F-23 | — | PHASE-11/VT-4 |
| F-24 | PHASE-03/VT-6 (fresh close codes), PHASE-05/VT-2 (replay) | PHASE-07/VT-4 |
| F-25, F-26, F-28, F-33 | — | PHASE-09; F-26 also PHASE-01/VT-4 |
| F-27 | — | PHASE-09/VT-4, PHASE-10/VT-4 (`tail --json`) |
| F-29, F-30 | — | PHASE-13/VT-1 |
| F-31 | — | PHASE-12/VT-2, PHASE-12/VT-4 (`tsconfig.json`) |
| F-32 | — | PHASE-14/VT-1 |

## The gate's time

28 of 30 s on 2026-12-22 (`test-broker` 23 s, the critical path), not the 23 s the design's §10 cites (a variance in the ledger).
`:rally` runs beside the other suites, but parallel parts share the machine and the database. Every phase measures the gate three
times on a warm database, with each part's time, and records them; a repeatable overrun blocks the next phase until the part
responsible is found and a remedy is agreed with the user at `/consult`. No test is dropped to meet the budget, and the
deterministic designs stay: aged rows, latches, injected limits (PHASE-01/EX-8, RV-045 F-19). The end-to-end rally test is
separately runnable; it leaves the gate only with the user's assent, then as a required check before close. It joins the gate at
PHASE-13 (no referee), whose EX-5 carries that rule, so its cost is measured before the trial; PHASE-14/EX-2 carries it for the
referee case (RV-045 F-37).

## Test fixtures the phases build

Each is on the criterion that needs it: `age-rally` over every time a view's ages come from, `turn_at` included (PHASE-01/EX-5); the
post-parse guard and its socket matrix (PHASE-02/EX-4); a per-child environment in `broker-process.lisp` (PHASE-06/EX-3); a stub
referee that leaves a marker (PHASE-07/EX-6, PHASE-16/EX-5, PHASE-08/EX-7); a latched stub referee with a readiness marker and
`unwind-protect` cleanup (PHASE-08/EX-8, EX-9); a thread starter as a
`make-broker` key, and `call-with-next-broker` with registry, limits and joined teardown (PHASE-17/EX-2, EX-4); the streaming tail
stub (PHASE-10/VT-4); the installed-home hook driver for the new events (PHASE-11/EX-4); `jj` in `TestHost`'s private bin and its
`replaceProgram` (PHASE-13/EX-3); a real hook child helper (PHASE-13/EX-5) and a referee registry for `TestHost.startBroker` (PHASE-14/EX-1).
Broker test files, each registered in the phase that creates it: `broker/t/rally-test.lisp` (1, 2, 6, 7; PHASE-01/EX-7),
`rally-tick-test.lisp` (16; PHASE-16/EX-6), `referee-test.lisp` (8, 17; PHASE-08/EX-10),
`process-runner-test.lisp` (6), all in `:rally`; `broker/t/core/rally-test.lisp` for the pure core. §10 names only the first
and the last; the others split the store layer by phase.

## Readings of the design recorded at planning

Each is a variance or a note in the commitment ledger.

- **Seams found by RV-046 (pi seam pass), read in the plan without reopening the design:**
  - A stop attempt by the holder records `:party-acted`: §2's condition c and §3's `last_act_at` count it as an act; §4's
    `stop-check` row omits the fact (PHASE-05/EX-3; intent variance on C-156). Same direction as the `ack` decision: §2/§3 win.
  - Rule 7 (binding to open) emits `(:rally-bound :rally :holder)`, defined in §3 but named by neither §2 nor §4 (PHASE-03/EX-2).
  - A stop while paused or stalled with a referee is stored and answers `pending` first (§7 rules 4–5), then `allowed`; §2's table
    gives the outcome (PHASE-04/EX-5).
  - The view's `holder-attempt` is the oldest unresolved attempt of the hold, else the latest, so the tick's 5 s deadline cannot
    miss a pending attempt followed by another (PHASE-01/EX-5; realisation variance on C-147).
  - `:rally-paused` carries the `see` bodies for the pending notice, as a pass does (PHASE-04/EX-6).
  - Editorial drift for reconcile, which the plan already follows correctly: §4's `rally-tick` row omits `:rally-noticed`,
    `:stop-resolved` and `:stop-allowed` (named in §4 prose and §7); §3's `:rally-opened` signature lacks `:holder`; §4's `report-turn`
    row names the column `turn_at` for `:turn-started`; §11 gives both hooks 5 s where §7 gives `Interrupt` 2 s.
- **`rally.lisp` and `wakes.lisp`.** §4 says `rally.lisp` "depends on neither" `mail.lisp` nor `wakes.lisp`, and also that
  `turn-pass-bodies`, in it, settles with `see` from `wakes.lisp`. It uses `wakes.lisp` and never `mail.lisp`; the purpose (pure, no
  cycle) holds (variance on C-143).
- **An `ack` and condition c — decided 2026-12-22.** §2's condition c and §3's `last_act_at` count only a rally message, a
  `report-turn` and a stop attempt as the holder's acts; §4 says activity, which includes an `ack`, records `:party-acted`. The user
  left the choice to the planner, who chose §2: an `ack` asks the referee but records no `:party-acted`, so it does not restart c's
  30-minute clock (intent variances on C-154 and C-164). PHASE-05/EX-3 builds it; PHASE-05/VT-5 and PHASE-16/EX-3 witness it;
  PHASE-04 tests only the pure age boundary (RV-044 F-9, RV-045 F-31).
- **`:rally-opened` gains `:holder`,** since an open without a referee is stored `open` with a holder (variance on C-117).
- **Reads for every input that passes or ends.** §4's Each-input table lists only "the rally" for `referee-answered` and
  `rally-stop`, but settling a notice needs the holder's open wakes "which the reads carry" (§4 Turn passing). Every such input reads
  them, with pre-minted notice IDs (C-543, RV-044 F-1).
- **Hook timeouts.** §11 gives one 5 s timeout for `Stop` and `Interrupt`; §7 gives `Stop` 5 s and `Interrupt` 2 s, inside Codex's
  1–3 s for that event (RV-042 F-23). The plan follows §7 (variance on C-432).
- **The runner's caps** apply only when capturing; with capture off (the notifier) both pipes are drained and discarded. Draining
  continues past stderr's 200-character head; stdout's 64 KiB cap ends the run.
- **The three stop limits nest:** the hook polls up to 3 s inside its own 4 s process limit inside the harness's 5 s hook timeout;
  the broker's tick records an attempt still unresolved 5 s after it began as allowed (PHASE-04/EX-4, PHASE-11/EX-2).

## Open items carried

- **RV-041** was verified and concluded at plan (3a9ec19). Its F-7 (stale framing in the scope and DEC-045) is refreshed at
  close-out as design §11 says.
- **inq-20** (does a `Stop`-hook continuation start a new turn ID, and so reset the send cap) and **DEC-056's early handover**: the
  trial records the first (PHASE-18/EX-3) and the real referee run the second (PHASE-15/EX-3). DEC-057 makes the design independent of the first.
- **Tuning** (DEC-059's nudge spacing, stall clock and refusal budget) is the user's, after watching real rallies: first at the
  PHASE-18 review.
- **The research baseline** reports drift (the scope changed and the design was added since research). The design supersedes the
  research's open questions; no research section is load-bearing for a criterion here.
- **Records at reconcile:** DEC-038 and DEC-040 extended by DEC-063; RSK-001 amended; the scope's Risks section and DEC-045's
  wording (RV-041 F-7); IMP-538 to name the meaning of `awaiting`.
