# Plan SL-003: launches and attachments

`plan.toml` has the phases and their criteria. `commitment-ledger.toml` quotes each commitment of the design beside the criteria that meet it.
This file explains the order.

## Overview

```mermaid
flowchart LR
  P1["1 IDs, registrations,<br/>processes"] --> P2["2 protocol,<br/>examples"]
  P2 --> P3["3 decisions"]
  P1 --> P5["5 files,<br/>/proc"]
  P3 --> P4["4 store"]
  P2 --> P6["6 socket server"]
  P4 --> P7["7 the check"]
  P5 --> P7
  P6 --> P7
  P7 --> P12["12 the requests"]
  P12 --> P8["8 broker<br/>process"]
  P2 --> P9["9 client"]
  P9 --> P10["10 stub launcher,<br/>harness"]
  P8 --> P10
  P8 --> P11["11 end to end,<br/>brief"]
  P10 --> P11
```

An arrow means "needs". The order of work is the order in `plan.toml`: by number, with phase 12 between 7 and 8. The plan review split it from phase 7,
and phase numbers never change. Phases 4, 5, 6 and 9 do not need each other, so they could run side by side, but
they share `justfile`, `flake.nix` and the ASDF file. One after another is simpler.

## Why this order

- **The pure core comes first (1 to 3).** It holds every rule and most of the tests, needs nothing running, and fixes the types that the other
  modules use. A mistake in the design's tables shows up here at little cost.
- **Then the modules that do input and output (4 to 6),** each tested alone against a real database, directory or socket.
- **Then the broker, in three steps.** Phase 7 joins the modules for the check, and phase 12 for requests, both inside the test process, where
  failures can be injected. Phase 8 makes a program of it, which only tests with separate processes can check.
- **The client after the broker.** It needs only the examples. By then the broker has shown whether the examples are right.
- **The stub launcher has its own phase** because it is the model for the real launchers (IMP-001).

## Choices made here, within the design

- **The state "has this connection said hello" is an argument of `core/protocol`.** The design gives the rule but no place for it. DEC-012 wants
  no rule outside the core.
- **`core/process` also says why a process is gone,** because the fact `launch-retired` carries the evidence.
- **Settings** are arguments of functions. The broker's script reads the database from PostgreSQL's usual `PG*` variables and the check interval
  from `POSTAL_CHECK_INTERVAL_MS`. It has no settings that make it fail: tests that need a failure load the broker and replace a function.
- **Examples cover single messages only.** `too-long`, `old-run`, `retired`, `hello-required` and `too-many-connections` depend on size or state.
  Tests of the core and the broker cover them.
- **The stub launcher is TypeScript** and uses Node's `process.execve`, which keeps the pid (tried with Node 24.22.3). eslint and tsc then cover it.
  The fake zmx is a small shell script.
- **The database lock and migrations are tested twice:** in phase 4 as functions, in phase 8 as the order in which a broker starts.

## Risks

| Risk | Where it is met |
|---|---|
| `fcntl` locks do not conflict within one process, and closing any handle of the file releases them | Phase 5 tests the lock with two processes |
| A read or write in SBCL that does not end after `shutdown` or a time limit | Phase 6, before anything depends on it |
| SBCL's own SIGTERM handling unwinds threads, possibly in the middle of an effect | Phase 8 |
| The gate outgrows 30 s (POL-001). It took 3 s before this slice. | Each phase notes the time that `just gate` prints. Time limits are settings, so no test waits 5 s. |
| Tests that fail leave brokers or sessions running | Phase 11, criterion EX-3 |
