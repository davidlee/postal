# SL-003: orchestration sketch

A working note for whoever drives this slice, launches and attachments, to its audit. **Not a contract:** the design and `plan.toml` outrank it.
Change it as the run teaches you something. Durable lessons go to `notes.md`.

Written 2026-12-16. Design locked, plan reviewed (RV-008, RV-009), slice `ready`, 0 of 12 phases done, phase sheets made with objectives only.

| | |
|---|---|
| Plan | `plan.toml` (12 phases, run in **file order**: PHASE-12 comes after PHASE-07) and `plan.md` (reasons, choices, risks) |
| Design | `design.md`, locked. The authority for every criterion. |
| Commitments | `commitment-ledger.toml`: 90 quotes from the design, each with its criteria |
| Harvest | `notes.md`. The run adds `## Implementation run` and `## Autonomy log`. |

## What is hard about this slice

The core (PHASE-01 to 03) is pure, and one test for each table row catches most mistakes. The danger is in PHASE-06 to 08: threads, sockets, a
lock and a signal handler. There a test can pass because it never reached the case that it names. So the strongest review and the negative
controls go there.

One mistake matters more than the others: **retiring a launch that is alive.** It cannot be undone. Any change that makes "gone" easier to reach is
read by hand.

## Shape

```
seat (/super-orchestrator)            hand-backs, escalations, morning report
  └── sub-orchestrator (Opus)         1-2 phases: sheets, gates, commits, doctrine state
        ├── pi implement              tests, code, repairs
        ├── pi judgement              checks each criterion; first review of the diff
        ├── pi review                 deep review of PHASE-03, 06, 07 and 12
        ├── Sonnet capsule-worker     byte-exact or rule-by-rule work, or after pi failed twice
        └── Opus capsule-worker       a diagnosis that two attempts missed
  Codex gpt-6.2-sol, high             one checkpoint, after PHASE-12
```

| Charter | Phases | Weight | Why |
|---|---|---|---|
| A | 01, 02 | medium | The core system, its test run and the shared examples. Everything later rests on them. |
| B | 03 | heavy | Both decision tables. The largest set of rules. |
| C | 04, 05 | medium | Two separate modules: database, files and `/proc` |
| D | 06 | heavy | Threads and sockets |
| E | 07 | heavy | The one path for changes, and the check |
| F | 12 | medium | Requests over the same path |
| | **Codex checkpoint** | | The broker before it becomes a program |
| G | 08 | heavy | Start order, failures, SIGTERM |
| H | 09 | medium | The TypeScript client |
| I | 10 | medium | Stub launcher |
| J | 11 | heavy | End to end, leftovers, the brief |

One writer at a time. The phases that could run side by side share `justfile` and the ASDF file.

**If a phase is parked,** these can still go on: 04 needs 03. 05 needs 01. 06 needs 02. 07 needs 03 to 06. 12 needs 07. 08 needs 12. 09 needs only 02.
10 needs 08 and 09. 11 needs 08 and 10.

## Machinery

- **Host gate:** `nix develop -c just gate`, from the repository root. Run on 2026-12-16: exit 0, 3 s. The bare shell will not do: its `sbcl` came from
  another project's environment.
- **Lisp only through `just` recipes.** A bare `nix develop -c sbcl` fails to find any library, because it inherits a source path that the recipes
  replace. For a single command, `env -u CL_SOURCE_REGISTRY` helps.
- **pi's sandbox** must be the project's own. The machine's default one has no `sbcl`, `node`, `biome` or database (probed 2026-12-16). The project's
  forms are built and linked in `.quotient/forms/`, and calls are refused as `form-unapproved` until the user runs `quotient allow` for each.
  The seat probes both after that: every gate recipe, a database test, a Unix socket, `node`, `zmx` and `jzon`.
- **A change to `flake.nix` changes the forms** and needs `~/flakes/bin/dev-envs-forms` and a new approval. `jzon` and `git` are already in. Do not add tools
  during the run.
- **What differs in pi's sandbox** (seen in the default one, probably the same): its own PID namespace with few processes; no
  `XDG_RUNTIME_DIR`; a guarded `git`. Tests must make their own directories, never rely on the host's. A test that works in one place only is a defect
  in the test.
- **Never run the host gate while a pi worker edits.** It would read half an edit.
- **pi's limits:** 60 requests, 900 s, 280k tokens a run. Write tests and code in separate runs. Give line ranges of `design.md`, not the file.
  Use `review` (`max` thinking) only where the table above says so.
- **Always name run ids** in `pi_agent_wait`. Without them it answers other sessions' runs.
- **Background tasks are on:** a spawned agent wakes its parent by a notification. End the turn and wait.
- **Scratch for pi:** `.doctrine/state/slice/003/`, which git ignores. pi does not see the session's scratchpad.
- **Doctrine:** `doctrine slice phase 3 PHASE-NN --status …`, `doctrine slice verify-vt 3`, and `doctrine slice record-delta 3 PHASE-NN --commit SHA` after each phase.
  Judge `verify-vt` by the phases that are done. It fails for the files that do not exist yet.

### Safety rules for tests

These run on the user's desktop, beside about 26 live zmx sessions.

- **Never** touch `$XDG_RUNTIME_DIR/postal`, the host's PostgreSQL, or real zmx sessions. Every broker in a test gets its own `POSTAL_RUNTIME_DIR` and a
  scratch database.
- **No test calls the real `zmx`.** Even `zmx list` can delete the socket of a session that is starting. The fake one is first on `PATH`, and each launcher test
  checks that before it starts.
- Kill only pids that the test started and still holds, never by name.
- Socket paths must stay under 108 bytes: use a short directory below `/tmp`.

## The loop for each phase

1. **Sheet** with `/phase-plan`: tasks, design line ranges, and the quotes of this phase's commitments
   (`grep -n 'PHASE-NN/' commitment-ledger.toml`).
2. **Red.** One pi run adds the packages, exports and empty functions, then writes the tests that `plan.toml` names. The sub-orchestrator sees each fail for
   the right reason, not for an undefined name.
3. **Green.** Another pi run implements. It may not change the tests; it reports a test that it thinks is wrong.
4. **Gate** on the host.
5. **Check:** a pi `judgement` run goes through every criterion and says which test would fail if it were broken. Then the negative controls below.
6. **Review:** a pi run on the diff against the design, on a review ledger. Always ask for two things: a wrong implementation that the tests would pass, and
   code that repeats an existing helper.
7. **Repair, gate, commit** by path, then phase status, `record-delta`, notes with the gate's time, autonomy log.

**Commits** go straight to `main`, as before. One for each phase, or more where the sheet says so. Never push.

## Phases: how each goes wrong

### A · PHASE-01 and 02

| Risk | Catch |
|---|---|
| The core suite runs in the image that already loaded PostgreSQL, so a forbidden dependency goes unseen | Control: use a `pomo:` symbol in the core and see `just test-core` fail |
| A stat line split at spaces | A process name with spaces and `)` |
| Another PID namespace checked after the boot | The test with both different |
| jzon turns `null`, `false` and `[]` into values that look alike, or keeps the last of two equal keys | Tests for each field. Ask the reviewer what a repeated key does. |
| Examples that both sides read but do not compare | An empty directory, or one of an unknown kind, fails the suite |

Sonnet may write the examples: they are exact text, and both languages build on them.

### B · PHASE-03

Give pi both tables word for word. Two red runs: the check, then requests and attachments. A pi `review` run afterwards. Read by hand:
every path to `launch-retired`, and that unknown never reaches it. `decide` must not read a clock, a file or a variable.

### C · PHASE-04 and 05

| Risk | Catch |
|---|---|
| A migration's number and tables commit separately | The failing migration has two statements, the second one bad |
| Postmodern's `*database*` left unbound in a new thread | The design's rule; a test from another thread |
| The `broker.lock` test runs in one process, where such locks never conflict | It uses a second process |
| The broker reads `broker.lock` elsewhere and closes it, which frees the lock | Review: the file is opened once |
| A link check and an open as two steps | The open itself refuses links |
| Deleting by pattern | Read by hand: three fixed names, no recursion |

### D · PHASE-06

| Risk | Catch |
|---|---|
| A thread stays blocked in `accept`, a read or a write | Count threads before and after; a time limit on every wait |
| A FiveAM check inside another thread is lost | Collect results, check them in the test's own thread |
| SBCL has no accessor for a socket's receive time limit | Try the approach in a short spike first. `notes.md` lists what SBCL offers. |
| A handler closes a descriptor that another thread still uses, and the number is reused | Review: one owner closes |
| Writing to a closed socket raises SIGPIPE | A client that leaves before the answer |

Run the suite 50 times in a row before the review. One failure is a defect, not bad luck. An Opus worker is justified here after two failed attempts.

### E and F · PHASE-07 and 12

| Risk | Catch |
|---|---|
| An effect carried out under the lock | Review: nothing in the locked part writes to a socket or deletes |
| Memory replaced before the commit | Control: move the line and see VT-1 fail |
| A test proves the failure case with a function that was inlined | Declare replaceable functions `notinline`, or pass them as arguments |
| A check and a `hello` read two versions of the file, and the older wins | VT-1 of PHASE-12 forces the order, without sleeping |
| A connection attached after its launch retired | Ask the reviewer and Codex |

**Codex checkpoint** after F, at high effort, on a review ledger. Scope: PHASE-03, 06, 07 and 12. Ask: who owns each socket and thread at each step? What
does the lock cover? Can a live launch be retired, or a retired one answered? It returns a list of interleavings, each marked as covered by a
named test, not covered, or impossible and why. Those not covered become new criteria in PHASE-08, with new ids. Its correctness findings are
repaired before G.

### G · PHASE-08

| Risk | Catch |
|---|---|
| SBCL's own SIGTERM handler unwinds threads in the middle of an effect | VT-3 holds a lock that the transaction waits for |
| The second broker migrates before it finds the lock taken | Its database still lacks a migration |
| Failure injection built into the shipped program | `plan.md` forbids it. The test loads the broker and replaces a function. |
| A broker that a test started outlives it | Cleanup by pid, also after a failure |

### H · PHASE-09

It needs only the examples. Timers must not keep the process alive: test that with a child process. eslint forbids `as` and long functions, so tell pi
before it writes. `node --test` covers `client/` only, never `spikes/`. Do not copy code from `spikes/`; they are probes.

### I · PHASE-10

Sonnet may take the launcher itself: six steps, in order, from the design. It is the model for the real launchers. Controls: match the session by
name only, and see the two-directories test fail; start the harness as a child, and see the pid test fail.

### J · PHASE-11

| Risk | Catch |
|---|---|
| "Same directory" compared by path | The handle opened before the broker starts. Control: let the stub replace the directory. |
| The gate goes over 30 s | Short intervals, and one broker for each test file where the cases allow it. Report the time; do not delete a test for it. |
| Leftovers after a failed test | VA-1: make a test fail on purpose, then look |
| The brief's edits go further than the design's list | The six rows, nothing else |

## Negative controls

Break the rule, see the named test fail, restore the file byte for byte, and record it in `notes.md`.

| Phase | Control |
|---|---|
| 01 | The namespace row moved below the boot row. State `Z` counted as gone. |
| 02 | Unknown fields accepted |
| 03 | Unknown treated as gone. An earlier run's adapter preferred for its later `started`. |
| 04 | The advisory lock taken after the migrations |
| 05 | The registration deleted before the directory. Links followed. |
| 06 | `close` without `shutdown` |
| 07, 12 | Memory replaced before the commit. The file read before the lock is taken. |
| 08 | SIGTERM left to SBCL |
| 09 | A new `id` when a request is sent again |
| 10 | The session matched by name alone |
| 11 | The launch directory replaced while the broker is down |

## Autonomy, beyond `/super-orchestrator`'s defaults

- **Decide, log, go on:** phase sheets, test names and paths in `plan.toml`, fixtures, splitting commits or a phase, wording slips in the design.
- **Defer:** real launchers (IMP-001), the production database role (CHR-005), anything for steps 4 to 6.
- **Stop and ask:** a change to what counts as gone; a protocol field, code or limit that the design does not name; a new dependency or a change
  to `flake.nix`; anything that touches the user's real runtime directory, sessions or `~/flakes`; a weaker lint rule or control; a race that stays
  unexplained after an Opus attempt; a phase that failed twice.

## Hand to `/audit` with

All phases completed, the gate green on the final tree, the controls run, all review ledgers concluded, the gate's time for each phase, the autonomy
log, and a list of design texts that were edited. Do not start the audit.

## Rulings

- 2026-12-16: the user accepted the design, and asked for this sketch after reading the summary of the plan.
- 2026-12-16: the user accepted the plan and this sketch, with one Codex checkpoint (`gpt-6.2-sol`, high, after PHASE-12) and commits straight to `main`, not pushed.

## Run log
