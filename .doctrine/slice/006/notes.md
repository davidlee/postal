# Notes SL-006: Wakes and send cap

## Harvest
<!-- single-copy: updated in place each harvest; ids only, never restated content -->
fresh-as-of: 2026-12-22 · close · on c576d83

### Produced
- slice scope, selectors and relations (98c1dee); plan and commitment ledger (0b74da8, 60a2c8c); RV-034, RV-035
- DEC-026, DEC-027, DEC-028, DEC-029, DEC-030, DEC-031, DEC-032 (words changed 2026-12-22), DEC-033, DEC-034
- PHASE-01 to PHASE-15: commits 41308e4 to bfaf15d; the installed code is 7c92950
- RV-036, the audit, with its reconciliation brief

### Learned
- EVD-041, EVD-042, EVD-043
- "PHASE-15: install, and the pairings", below

### Open
- ISS-001 (ISS-002 is resolved, ISS-003 accepted)
- RSK-001, accepted and live since the install
- CHR-009, before daily use

## User rulings

- 2026-12-21: go to wakes in the real harnesses before the CLI. Steps 5 and 6 are one slice; split it if the design gets unwieldy. Confirmed at inq-13: the slice stays whole.
- 2026-12-21: the plan is approved, and so is the temporary, uncommitted edit of `flake.nix` for the Claude probe (PHASE-01/EN-2), while no other phase is in
  progress. The implementation runs with `/super-orchestrator`.

## Questions that the research adds

Answered: 1 by DEC-026, 2 and 4 by DEC-028, 3 by DEC-027. 5 and 6 by DEC-033.

1. **Who writes a wake to a connection.** Only the connection's own thread may write (`broker/socket-server.lisp:3-13`), and it waits in a read between
   requests. Effects run on the thread that made the change (`broker/broker.lisp:164-188`), so an effect that waits delays a sender's answer or the check of every launch.
2. **Coverage makes `inbox` write.** It has to cover exactly the deliveries that were shown (`more: true` leaves some out). SL-005 records nothing for a read.
3. **Time between attempts.** The brief allows three attempts and gives no interval. Quick failures would end in `failed` at once.
4. **Mail from before the migration** has no wake state. Leaning to `quiet`, which avoids a burst of wakes at the upgrade.
5. **`CODEX_HOME`** does not reach Codex's postal server, so `codex queue` uses `~/.codex`. This matters for a session with another home.
6. **A silent failure in Claude.** Its inbox answers a dropped message like a good one (EVD-041), so a wake that is `requested` can have had no effect. Turn reports could show it.

Adapters that run today leave `wake` out of their hello. If dispatch respects that, the broker can be upgraded before them.

## Design triage (2026-12-21)

| Kind | Items |
|---|---|
| Open questions | Who decides that a wake is due, and who writes it. How an attempt ends, and the time between attempts. What is stored, and how a read records coverage. Mail from before the migration. The turn-start exchange. A cap other than three. What the real adapters need (`CODEX_HOME`). Whether the slice splits. |
| Risks | RSK-001 (the user rules on it). RSK-003 (a fix, no question). The gate's 30 s budget: 22 to 25 s are used. Claude drops a message without a sign (EVD-041). |
| Assumptions | An adapter that leaves `wake` out of its hello gets no wake, so the broker can be upgraded first. A wake line is far smaller than a socket's buffer. |
| Shaping decisions | DEC-002 (notice), DEC-004 (the broker chooses the adapter), DEC-007 (30 s), DEC-010 (Codex waits), DEC-011 and DEC-012 (one transaction; decide, commit, act), DEC-020, DEC-021 |
| Governance | ADR-001, ADR-002, POL-001, CON-001. No standards or specs exist. |

**Trial: one thread can wait on two descriptors in SBCL** (scratch script, 2026-12-21). `poll` on two pipes through `alien-funcall`: 200 of 200 rounds woke on the right
descriptor, 15 µs on average, 1 ms at worst. The garbage collector interrupts the call with `EINTR` (20 times), so it must be repeated. SBCL's own
`wait-until-fd-usable` takes only one descriptor.

## Working notes

**`doctrine design apply`.** Nodes in one payload are applied in text order, so `inq-10` comes before `inq-9`: declare parents and needs in an earlier payload. `provenance` is an
object: `{"provenance": "agent-proposed"}`.

## Drafting (2026-12-21)

`design.md` is drafted. Trials behind it, all on the throwaway dev cluster or in a scratch script:

- **Migration `0003`** applies through the store's own reader (`pomo:read-queries`) to a database at `0002` with 50,000 messages, and can be taken back without losing a delivery.
  The query for open wakes used the partial index.
- **RSK-003.** For a failed check, cl-postgres prints the row in `DETAIL`. For bad JSON it prints parts of the text in `DETAIL` and `CONTEXT`. The error's message had no mail text either time.
- **`poll` on two descriptors:** a hangup on the first (`POLLHUP`, 16) is reported together with a byte on the second.
- **Gate, 22 s:** test-broker 19, test-program 14, test-e2e 7, test-client 7, test-mail 6, lint-ts 4, the others at most 1. A new part that runs beside them has room.
- **`~/flakes`:** the jail's launcher script calls `postal-launch` in its own environment (`agents/postal-launch.nix`), so `POSTAL_SEND_CAP` arrives without a change. Read, not run.

The user settled both questions of the draft on 2026-12-21: a stranded notice about a reply is quiet (DEC-034), and the words of the hint and the notice stand (DEC-032).

## Review (2026-12-21)

Informal passes: pi, then GPT (`gpt-6.2-sol`), each ruled on by an Opus agent that did not write the design, and a last pi pass that found every correction in place.
The formal pass was waived by the user.

**A further pass** would probe what only running code can show: the outbox and pipe under load, the adapters' time limits against fake peers, and the gate's time with
the suite `:wakes`. Red/green tests show those sooner than another reading. The next full review is better spent on the plan.

## For the plan

Assumptions of the design (§8) to test early, before code rests on them:

- **pi keeps `details`** on a message that `before_agent_start` returns. The design names no check for it. Try it before the notice in pi's extension is built.
- **A wake in a jail on Claude 2.1.353.** Try it before the Claude adapter is built (design §8, "First").
- **The gate's 30 s.** Measure when the suite `:wakes` is added.
- **The words of the hint**, above all the last sentence, on each model: in the checks with real harnesses.

Order: broker and stub harnesses, then the real adapters, then the six pairings. The end of the stub phases is the clean point for a split, if the plan gets too big.

## Planning (2026-12-21)

- **Baseline of the gate:** 23 s. test-broker 20, test-program 15, test-e2e, test-client and test-mail 7 each, lint-ts 4.
- **Installed that day:** Claude Code 2.1.353, codex-cli 0.177.3, pi 1.10.0.
- **The research advisory** reports drift in `slice-006.md` and `design.md` only. The design's paths and names were checked against the tree; all exist.
- **A gap in the design's text:** §8 says that two end-to-end tests are new and names one. The plan names the other (`plan.md`, "Choices made here").
- **Reviews:** two fresh Opus agents, 17 findings, no blocker, all fixed and verified.
- **For PHASE-12:** `startMcpServer` in `tests/testing.ts` passes only two variables to the server. VT-4 needs the inbox variables and a `PATH` with a fake `codex`.

## Implementation run

Started 2026-12-21 with `/super-orchestrator`, in the main worktree, on `main`. PHASE-01 to PHASE-14; the run halts before PHASE-15. Each charter points here.

- **Host gate:** `just gate`, from the repository root. Baseline at a622fad: green in 22 s of the 30 s budget. It runs its own parts side by side. It reports a time
  over budget and does not fail for it, so read the time.
- **quotient forms:** `read` cannot write to the checkout. `implement` can, and passes every gate recipe except `lint-sh` (`shellcheck` is missing there). There are no
  sandbox-only test failures. `pi`, `codex`, `claude` and `python3` are missing in both, so a probe of a real harness runs on the host.
- **Workers:** pi by default; Sonnet or Opus where the task earns it. The ruling of SL-005 (choose by the task) was not repeated for this slice.
- **Slow commands (session instruction, 2026-12-21):** still run every check, just as often. Run independent slow commands side by side in one tool call; a script written to
  check or measure something should finish in about a minute, unless a reliable answer needs longer. Do not overload the machine, and do not run anything beside a
  measurement of the gate's time.
- **PHASE-01 runs beside PHASE-02 and PHASE-03.** For that, its Claude probe uses a copy of the real jail script, as SL-005's PHASE-01 did, and does not edit `flake.nix`.
  The user's approval of that edit holds only while no other phase is in progress.
- **Scratch Claude home:** logged in; a one-line prompt was answered on 2026-12-21.
- **Installed:** Claude Code 2.1.353, codex-cli 0.177.3, pi 1.10.0, the versions that the plan names.
- **PHASE-15 needs the user** (its EN-2). No push, and no edit of `~/flakes` or a harness home, has been agreed.

## Probes (PHASE-01)

2026-12-21: pi 1.10.0 and Claude Code 2.1.353, each in a copy of its real jail script. Both of the design's assumptions hold, so no `/consult` is needed for PHASE-12/EN-2 or
PHASE-13/EN-2.

| criterion | result | record |
|---|---|---|
| EX-1 pi keeps `details` on the notice; they do not reach the model | positive | EVD-042 |
| EX-2 a jailed Claude wakes from a post, before and after its first prompt; close after 8 to 16 ms | positive | EVD-043 |

## Autonomy log

One line per decision: phase, what, why, tier (decided / deferred / escalated).
- PHASE-01: both probes ran in copies of the real jail scripts, with an empty jail home and the SL-002 mounts, so `flake.nix` was not edited. pi ran jailed too: its
  host login had expired in SL-005, and a host run would write to the user's pi home. (decided)
- PHASE-01: `spikes/claude/stub.ts` reports the time to the close, and pi's probe also looks for the turn's ID in the payload that pi sends to the provider. (decided)
- PHASE-02: in facts, `:status` and `:outcome` are string designators (`:no-effect` or `"no-effect"`), so the core can use keywords. A fact that names a delivery without
  a row in `wakes`, or a hint that is not open, is an error. A new run without a cap clears the old one. (decided)
- PHASE-03: every broken rule of the reports and of a wake's result is `bad-message`, 101 deliveries and a reason of 201 characters included; `field-too-long` stays for what
  an agent writes. An error's control characters become spaces before the cut to 200. (decided)
- PHASE-03: the client answers a malformed wake `unknown-type`, as today, and stays connected. (decided)
- PHASE-03: pi's gateway refused with `401 pi-2: budget exhausted`, from 02:55Z on, so two Sonnet workers wrote the tests and the code. (decided)

- Seat, 2026-12-21: pi still had no budget at 03:05Z. Until it has, Sonnet does the phase work, with Opus for judgement. Each charter tries pi once at its start, and goes back to it
  if it answers. (decided, reported to the user)
- Seat, 2026-12-21: the user reset pi's budget at 03:05Z; pi is the default again. (user)
- PHASE-04: a limit counts as reached at its exact age: 30 s ends the attempt, and at 10 s and 600 s the next hint may go. (decided)
- PHASE-04: beside the design's four functions, `attachments` has `carry-hint`, `forget-hint` and `hint-carrier`. A result counts when its connection is `eql` to the
  `hint-carrier` of its ID; the hint may be carried by an adapter of an earlier run. (decided)
- PHASE-04: `wakes` and `attachments` type IDs as strings, because EX-1 lets `wakes` use only `attachments` and `protocol`; `make-wake-request` checks that a new hint's ID is a UUID. (decided)
- PHASE-05: `next-line` takes the outbox in every round of its loop, not only at its start and after a byte. The promise is the same and there is one place for it. (decided)
- PHASE-05: a connection for which no pipe can be made is closed and reported, and the launch goes on accepting. (decided)
- PHASE-05: `wait-until-usable` keeps its name and arguments and now calls `poll` for both directions, so there is one wait and no test of today changed. (decided)
- PHASE-05: no Opus review: 20 of 24 mutants were killed, the other four are equivalent, and 54 runs of the suite were clean. (decided)
- PHASE-06: pi answered `402 Insufficient Balance` (the provider's account) at 03:51Z and again at 04:03Z, so Sonnet wrote the tests and the code. (decided)
- PHASE-06: a delivery's `wake` is NIL in the core when it has no row in `wakes`; the word `quiet` is made only for the result. (decided)
- PHASE-06: only a check that retires a launch reads wakes, and its `wake-reads` has no hint, because nothing can start one before PHASE-08. (decided)
- PHASE-07: pi answered again at 04:08Z and did all worker runs; no Claude subagent was needed. (decided)
- PHASE-07: the count also rises while the turn is unknown, as design §6's table has no exception; the next `report-turn` sets it to 0. (decided)
- PHASE-07: for a cap of 1 the refusal says "its 1 message", in the singular; every other cap has design §6's words. (decided)
- PHASE-07: `POSTAL_SEND_CAP` takes plain decimal digits only: no sign, space, leading zero or exponent. (decided)
- PHASE-08: the rule for a result is `take-result` in `core/wakes.lisp`; the design names no function for it. It asks for the running hint, its ID and its carrier. (decided)
- PHASE-08: each check of a live launch reads `read-wake-reads`, also one that finds a new run, which then takes no step. One rule for what is read is simpler, and the query is small. (decided)
- PHASE-08: the fourth row of design §5's failure table (a wake that goes out late) is not in EX-4's list and has a test too, `a-wake-that-goes-out-late-changes-nothing`. (decided)
- PHASE-08: cheaper waits, no test dropped: two outbox tests use the order of lines in place of 0.3 s of silence, the garbage collector's test has a limit of 0.2 s, and `wait-until`
  looks every 2 ms, not 10. The negative controls of the changed outbox tests were run again. (decided)
- PHASE-08: no Opus review: 29 mutants of the rules, the reads and the order of commit and post were all killed, and the new tests ran 135 times each, three at once. (decided)
- PHASE-09: the turn comes from the hook's event alone, at `UserPromptSubmit` only: Claude's `SessionStart` can carry a `prompt_id` that belongs to no turn. A turn ID that the broker would
  refuse counts as none, and the conversation is still given. (decided)
- PHASE-09: several requests on one short connection are a function, `onShortConnection(place, work, limit)`, that gives `work` a `request`. The next request can so depend on the last answer, and
  `reportConversation` goes through it. (decided)
- PHASE-09: a pi run that changed when a request counts as sent, to pass a test with a race in it, was stopped. The test was at fault and is repaired; the rule is unchanged. (decided)
- PHASE-09: no Opus or Sonnet worker: 27 faults put into the code by hand; 26 were found, and the other changes nothing that can be seen. (decided)
- PHASE-10: design §8 names one core test, `what-wakes`, for every row of §2, and PHASE-06 had split it into three. They are one test of that name now, with every check of the three
  (`test-core` still makes 8,370). (decided)
- PHASE-10: the stub harness has a waker only with `--needs`; `startBroker` takes the time between checks, so that a broker can stop before an attempt. (decided)
- PHASE-10: "a question and its answer" also has a cap of 1 from `POSTAL_SEND_CAP`, and a's waker answers `uncertain`, so the cap and an outcome go through the real launcher and client once. (decided)
- PHASE-10: Opus read the tests against the table, because that is judgement about tests that somebody else wrote. It added five checks. (decided)
- PHASE-11: `readPendingMail` in `client/protocol.ts` reads the answer to `report-turn`, for the hook and later pi. An answer that breaks the protocol counts as no mail, so a text never gets into the notice. (decided)
- PHASE-11: the hook's one timer, from the start of its process, is the limit of everything, and `onShortConnection` keeps its default behind it. Before it prints, the hook looks at the time again. (decided)
- PHASE-11: if nobody reads the notice, the hook sends no `report-notice`. The design does not name the case; "once that write has completed" does. (decided)
- PHASE-11: no test of the shipped hook against the real broker in the gate: its 1 s would make a test fail by chance on a busy machine. The measurement of EX-4 did it 390 times. (decided)
- PHASE-12: EN-2 holds without a new probe: the installed Claude is 2.1.353, the version of EVD-043. (decided)
- PHASE-12: a reason holds an error's code and not its message, because Node's messages name the socket's path, which is a value of the environment. Codex's error output goes in as it is, its first 200 characters. (decided)
- PHASE-12: a waker takes its environment as an argument and has no default, so a test cannot reach the real inbox by leaving something out. `ServerOptions` requires a waker. (decided)
- PHASE-12: Codex without a conversation is `no-effect`, and nothing is run. The broker sends no such wake. The design's table does not name the case. (decided)
- PHASE-12: exit code 1 counts as no effect only once Codex's error output has closed. If a process that it left behind still holds it, that may yet queue something, and the limit makes it `uncertain`. (decided)
- PHASE-12: a server that ends while `codex queue` runs does not wait for it, and kills it. After a SIGTERM to the server alone, the child runs on. (decided)
- PHASE-12: no Opus review: every cell of the table read and tested, 31 faults put into the wakers, 30 found, and the last was shown by hand (no free descriptor). (decided)
- PHASE-13: EN-2 holds without a new probe: the installed pi is 1.10.0, the version of EVD-042. (decided)
- PHASE-13: the reason of a failed wake is `sendMessage failed: ` and the error's message. It is pi's own text and the only clue, and it cannot hold mail, because postal gives pi nothing but the hint. (decided)
- PHASE-13: a turn whose `ctx` gives no conversation (a stale one, or an ID that the broker would refuse) is not reported, and starts without a notice. The design does not name the case. (decided)
- PHASE-13: if another extension takes the notice out of one request, a later request of the same turn that has it still counts. (decided)
- PHASE-13: no Opus review: 27 faults put into the extension, all found. (decided)
- PHASE-14: the descriptions say more than design §7's table in three places: `wake` "in the result", because "answer" is the peer's reply in the sentence before it; a reply to a reply is quiet; and `postal_inbox` keeps
  "when the user asks you to check mail". (decided)
- PHASE-14: `docs/install.md` also says to start each harness again after going back to a commit from before wakes. Its hook reports no turn, so the count of a known turn would never start again. Read in the code, not tried. (decided)
- PHASE-14: the reading found old sentences that were wrong or unclear too (the blank variable, `applied: false`, approval of hooks, what the hook reports). Corrected with the rest. (decided)

## Worker passes

| Phase | Worker | Cost | Outcome |
|---|---|---|---|
| PHASE-02 tests | pi `implement` | $0.13 | Kept. An existing test wrote its row at `0001` through the store, which had to be changed. |
| PHASE-02 code | pi `implement` | $0.08 | Kept after a cleanup: it had two SQL paths in the store, only for that test. |
| PHASE-03 tests | pi `implement`, two runs | $0.04 | Failed: the budget. Nothing written. |
| PHASE-03 tests | Sonnet | | Kept. One type annotation was missing in `client/protocol.test.ts`. |
| PHASE-03 code | pi `implement`, then Sonnet | $0 | pi: the budget. Sonnet's code kept, with docstrings changed. |
| PHASE-04 tests | pi `implement` | $0.13 | Kept after three repairs: helpers read a body's plist one place off, one assertion contradicted the contract, and hint IDs were no UUIDs. |
| PHASE-04 code | pi `implement` | $0.08 | Rules right, code tidied. To please the short hint IDs of the tests it built a struct past its type check with SBCL internals, and said so. Removed; the tests now use UUIDs. |
| PHASE-05 tests | Sonnet: race tests that must follow a contract closely | | Kept. It tried them on a throwaway implementation and on mutants. One test asked for a `notinline` in the code only for its sake; it now wraps `connection-for`. |
| PHASE-05 code | pi `implement` | $0.05 | Green at once, then tidied by hand: a return value of `answer` could leave `next-line` as a line, one failed close skipped the next, and the header had lost a rule. |
| PHASE-06 tests | pi `implement`, then Sonnet twice (sockets; pure core) | $0 | pi: no balance. Sonnet's tests kept. Two expectations were out of date with the contract and were corrected by hand. |
| PHASE-06 code | pi `implement`, then Sonnet | $0 | pi: no balance. Sonnet's code kept. It reported the two wrong expectations and did not touch them. |
| PHASE-07 pure tests | pi `implement` | $0.21 | Kept. Four copies of one message became one helper, and two acks that acknowledged nothing now do. |
| PHASE-07 launcher tests | pi `implement` | $0.06 | Kept. The table of bad values repeated the whole line 18 times; shortened. The launcher's code (20 lines) by hand. |
| PHASE-07 socket tests | pi `implement` | $0.22 | Kept. The race tests alone missed one wrong broker (see "from PHASE-07"); a check was added by hand. |
| PHASE-07 code | pi `implement` | $0.14 | Kept, then simplified: an order shared through `format` made `read-inbox` harder to read. It reported a log test that was out of date and did not touch it. |
| PHASE-08 pure and store tests | pi `implement` | $0.21 | Kept as written. |
| PHASE-08 socket tests | pi `implement` | $0.23 | Stopped at its context limit before the last edit landed; the text was taken from its `events.jsonl`. The cases were right. Rewritten by hand to a third of the length, with stricter reasons and two wrong brackets and one wrong parameter repaired. |
| PHASE-08 code | pi `implement` | $0.10 | Kept, then tidied: the retirement looked for the ended hint among the facts, and `decide-check` had grown too long. It stopped at the wrong brackets and reported them. |
| PHASE-09 tests | pi `implement` | $0.15 | Kept, then shortened. Two of its tests could pass or fail by chance: a request made before the client had seen the end of its connection, and an old wake that ended before the new connection was in use. |
| PHASE-09 code | pi `implement` | $0.11 | Stopped after 30 requests. To pass the first of those tests it counted a request as sent only once its write had succeeded, which would call an unsafe retry safe. It should have reported the test. Its waker and its turn were kept; the rest was rewritten by hand at half the length. |
| PHASE-10 stub harness and e2e tests | pi `implement` | $0.10 | Right at once, then shortened by a third: checks of a value's type were in the tests in place of the helpers. |
| PHASE-10 reading of the tests, EX-4 | Opus | | Kept. Every row and test read, five checks added, each red against a fault first. |
| PHASE-10 reading of the documents, VA-2 | pi `judgement` | $0.13 | Ten remarks, nine led to a more exact sentence. The tenth (a migration writes to rows that are called immutable) needs no change. |
| PHASE-11 tests | pi `implement` | $0.15 | The cases were right; rewritten by hand to half the length. Its test of a late answer could not fail: it waited for a `data` event that the client never gets. It said so. Its `rm` also deleted a script of the sub-orchestrator in the shared scratch directory. |
| PHASE-11 code | by hand | | About 40 lines, less than a brief. The tests found one fault: a failed write counted as completed. |
| PHASE-12 tests of the wakers | pi `implement` | $0.19 | Stopped after 10 minutes, once it was only trying faults. The cases were right; rewritten by hand, because it had packed several statements into a line to stay within the brief's length. Its fake `codex` used a whole CPU. |
| PHASE-12 code and the other tests | by hand | | About 165 lines, written beside pi from the same contract. pi's tests passed on it at once. |
| PHASE-13 tests | pi `implement` | $0.22 | Stopped at its request limit. The cases were right, and its first version was readable; to stay within the brief's length it then packed several behaviours into one test. Rewritten by hand. Do not give a length in a brief. |
| PHASE-13 code | by hand | | About 85 lines, written beside pi from the same contract. |
| PHASE-14 text and tests | by hand | | Less than a brief: the words are in the design, the facts in these notes. |
| PHASE-14 reading of the documents, VA-1 | pi `judgement` | $0.22 | Twelve remarks, each checked in the code or the records and each right. All led to a change. |

## For the next phases (from PHASE-05)

- **`post (server launch-id connection message)`** is exported by `broker/socket-server.lisp`. It returns NIL or a reason (a string), as the other effects' functions do. NIL means "left in the
  outbox", not "sent": the connection can still end first, and then nothing says so but its detachment (row 1 of the check's table).
- **A message that is posted before the first line** would go out before the hello's answer. The broker cannot do that, because it knows a connection only once its hello is stored. Keep it so.
- **A post is written by the connection's thread,** so a thread that waits for the state lock or the database holds its own wakes back, and nobody else's.
- **`broker/t/outbox-test.lisp`** has helpers for the tests of `:wakes`: `next-received` (a line, `:END`, or `:NOTHING` after a limit), `receive-lines`, `a-wake`, `wake-text`, `with-busy-connection`.
  It is loaded after `test-broker` and before `check-test`; `wakes-test.lisp` belongs after `mail-test` if it uses that file's helpers.
- **The gate's time:** 22 to 23 s with `:wakes` (22 to 24 before). `:wakes` takes 5 to 6 s of its 8 s target, of which about 3.5 s are the outbox tests and the rest is loading. So PHASE-06 to
  PHASE-08 have about 2 s for their tests before the target is reached, and more before the gate is slower: `test-broker` needs 19 s.
- **Two test recipes at once** on a stopped dev database fail, because both start it. Run `just db-up` first.

## For the next phases (from PHASE-04)

Reported by PHASE-04's sub-orchestrator; check against `broker/core/wakes.lisp`.

- **PHASE-06:** `(see open deliveries)` gives `:mail-seen`, then `:wakes-changed :unneeded` for those that were waiting. It gives NIL when no unseen open wake is concerned.
- **PHASE-08, next step:** `(next-step reads attachments run conversation)` returns three values: bodies, attachments, and `(CONNECTION . wake-request)` or NIL. The bodies lack
  `:launch`; `stamped` in `decide.lisp` adds it.
- **PHASE-08, results:** a result counts when its connection is `eql` to `(hint-carrier attachments ID)`. Then call `end-hint` and `forget-hint`.
- **PHASE-08, retirement:** `settle-retired` returns only bodies, so `decide` must clear the hint from the attachments itself.
- **PHASE-08, reads:** `make-wake`, `make-hint` and `make-wake-reads` need every slot. The store's status and outcome strings must become keywords, and SQL null NIL. `age` may be negative.
- **Time of `:wakes`:** 5 to 6 s after PHASE-05, and PHASE-08/EX-6 allows 8 s. Tests that need no socket belong in the core's suites (seat).

## For the next phases (from PHASE-06)

- **PHASE-07, the cap:** `reply-wakes-p` in `core/mail.lisp` also asks whether the original is a reply, so it is not "the first reply". The free reply of design §6 depends on `original-replied-p` alone: the first
  reply to a reply does not wake, and is free.
- **PHASE-07, `report-notice`:** `(see open-wakes deliveries)` is all it needs. `read-open-wakes` in the store gives the caller's open wakes, so another launch's ID has no effect by itself.
- **PHASE-08, reads:** `wake-reads` in `broker.lisp` reads only for a check that retires the launch (`retires-launch-p`), with `:hint nil :new-hint nil`. It has to read every live launch, with its hint. Until then a retirement
  would not end a hint, and nothing can start one. The core's half (`retirement-bodies` in `decide.lisp`) ends it already and is tested, except for clearing the attachment's slot.
- **PHASE-08, `conclusions-of-check`** in `broker/t/check-test.lisp` now lists four things: the conclusion, the evidence, the mail and the wake reads.
- **Helpers in `broker/t/wakes-test.lisp`:** `wake-versions` (rows with `xmin`, so any write shows), `call-seeing`, `check-inbox-writes-nothing`, `wake-state`, `insert-pending-letters`.
- **Negative controls:** 15 mutants of the rules, the reads and the log, all killed.
- **Time:** the gate 23 s. `test-wakes` 6 s inside the gate and 5.1 s alone; PHASE-08/EX-6 allows 8.

## For the next phases (from PHASE-07)

- **A `report-turn`** is a `report-conversation` with a turn: the struct includes it. So in a `typecase`, `report-turn` comes first.
- **PHASE-08, results:** `report-received` (`core/decide.lisp`) holds the connection's run and a read set by the type of the report. A wake's result needs its own input, because it has no answer and is not
  judged by the run.
- **PHASE-08, one transaction:** `the-count-changes-in-the-transaction-of-the-send` shows how to prove it: it notes `now()` and the state lock at `read-launch`, `decide` and `store-fact`. A race test alone did not
  find a broker that decides in one transaction and stores in the next, because the same thread gets the lock again at once.
- **PHASE-09 and later, the launch's row:** `turn` is null until the first `report-turn` of a run; `sends` counts then too, but no cap applies.
- **Launcher, words:** `postal: POSTAL_SEND_CAP is "1001", not a whole number from 1 to 1000, so the default cap applies`. `010`, ` 3` and `1e2` are bad values. A launch that is declined says nothing.
  `docs/install.md` does not have the variable yet (a later phase's criterion).
- **Helpers:** `turn-line`, `notice-line` and `register ... :send-cap` in `broker/t/test-broker.lisp`; `launch-sends`, `launch-snapshot` and `race-two-requests` in `broker/t/wakes-test.lisp`.
- **Negative controls:** 18 mutants of the rules and reads, all killed. The races: 2,000 rounds of sends and 2,000 of replies without a fault; with the decision outside the lock, almost every round fails.
- **Time:** the gate 24 s (`test-broker` 20). `test-wakes` 7 s inside the gate and 5.7 s alone; PHASE-08/EX-6 allows 8, so new socket tests there have to be few.

## For the next phases (from PHASE-08)

- **PHASE-09, what the broker answers to a result:** nothing. An accepted result, a late one and one with an unknown ID look the same to the client. Only a bad line (`bad-message`), a retired launch
  (`retired`, and the connection ends) and a failed transaction (`internal`, and the connection goes on) give an error with the wake's ID.
- **PHASE-09, two wakes at once:** after a hint has ended by the 30 s, a late line and a newer one can reach the same adapter together, each with its own ID.
- **PHASE-10, a check's order** is that of the registration files, not of the names. So in one check a launch may get its hint before or after another one retires; a test must not count on either.
- **After an `uncertain` hint** the next mail is hinted at once: only `requested` (600 s) and `no-effect` (10 s) hold a hint back. This is design §2's table.
- **Helpers in `broker/t/wakes-test.lisp`:** `with-adapters`, `delivered`, `hint-of`, `read-wake`, `no-wake-came`, `finish-hint`, `age-hint`, `check-ended-uncertain` (its word tells which row of the table ended the
  hint), `check-changes-nothing`, `check-nothing-is-held`, `fill-socket`. `hello-line` has a key `:wake`.
- **One variable, two files:** `*requests*` was defined in `test-broker.lisp` and in `outbox-test.lisp`, so an outbox test failed whenever it ran after enough other tests. Renamed in the second.
- **EX-6, three gate runs in a row** on 2026-12-21, load average 7 of 32 CPUs (the desktop, no other work of the run): 23, 22 and 23 s. `test-broker` 20, 19, 20; `test-program` 15; `test-e2e` 8; `test-wakes` 8, 7, 8;
  `test-client` and `test-mail` 7; `lint-ts` 5. The recipe counts whole seconds; measured apart in three more gates, `test-wakes` took 6.9, 7.0 and 7.2 s. Alone it takes about 6.

## For the next phases (from PHASE-09)

- **PHASE-10 and PHASE-12, a waker:** `connectAdapter({ socketPath, run, waker })`, with `Waker` from `client/connection.ts` and `WakeOutcome` from `client/protocol.ts`. The client makes the reason clean and short
  (`wakeResult`), so a waker gives the text as it is. It has no time limit of its own for a waker: one that never ends sends nothing, and the broker ends the hint after 30 s.
- **Two wakes** at once call the waker twice, side by side.
- **PHASE-11, the hook:** `readMainEvent(event)` gives `{ conversation, turn }`, or undefined for an event that is not the main session's. The shipped hook uses only the conversation today.
  `onShortConnection(place, work, limit)` (`client/report.ts`) gives `work` a `request`; its limit starts at the call, so the hook has to take off the time since its process started. What the hook prints
  belongs inside `work`, between the two requests. The limit does not stop `work` itself: only its requests fail, so look at that before anything is printed late.
- **PHASE-11, errors:** an error of the broker (`old-run`) fails that request inside `work`. If `work` does not catch it, the result is undefined.
- **PHASE-13, pi:** `adapter.request("report-turn", { conversation, turn }, 1000)`. A request does not check its fields, unlike `reportConversation`. After the limit it is never sent; one that was written may still
  have reached the broker.
- **Time:** the gate 23 s; `test-client` 8 s.

## Acceptance of the stub harnesses (PHASE-10/EX-4)

Design §8's faults table, row by row, on 2026-12-21. Each test was found under the table's name, read against the whole row by an agent that did not write it (the end-to-end ones by the sub-orchestrator), and passed in the gate.
Files: `cw`, `cd`, `cm`, `ca` are `broker/t/core/` `wakes-`, `decide-`, `mail-` and `attachments-test.lisp`; `w`, `o`, `m`, `s` are `broker/t/` `wakes-`, `outbox-`, `mail-` and
`store-test.lisp`; `e2e` is `tests/end-to-end.test.ts`. **Bold**: the row needed a check that was missing.

| Row | Test |
|---|---|
| Response lost after commit, then retry | w `a-lost-answer-and-a-retry-leave-one-wake` |
| Response lost, the recipient retires, then retry | m `a-send-retried-after-its-recipient-retired-returns-the-first-result` |
| Restart with mail pending; stop before the attempt | e2e "a waiting wake is sent after a restart" (new) |
| Broker stops after the attempt starts | w `an-attempt-that-a-restart-cuts-off-is-uncertain-and-not-repeated` |
| Restart or reconnect mid-turn | w `the-count-of-a-turn-survives-a-reconnect-and-a-restart` |
| The current turn is reported again | cd `the-same-turn-keeps-the-count` |
| A background thread reports a turn | `client/main-session.test.ts` "a sub-agent's, a review's and a background thread's prompt report nothing" |
| Rewind or fork, then a new turn; interrupted turn | cd `another-turn-starts-a-new-count` |
| Mail arrives during an attempt | cw `one-hint-at-a-time` |
| Mail is read, then `requested` or no effect | cw `a-result-after-the-read`; w `later-mail-is-hinted-at-once-after-a-read`, **the read before the result** |
| Failure between the turn start and its notice | w `a-turn-report-alone-covers-nothing`, **the wake still goes out during the turn** |
| Mail is read while its wake is `waiting` | w `mail-that-is-seen-first-is-unneeded` |
| An attempt has no effect | cw `three-attempts-without-effect-fail-with-a-pause-between` |
| A hint is accepted but no turn starts | cw `an-unseen-hint-holds-later-mail-for-ten-minutes-and-no-longer` |
| Mail arrives while the inbox is read | w `mail-that-an-inbox-did-not-show-keeps-its-wake` |
| Sender stops reading its socket | w `a-sender-that-does-not-read-delays-no-wake` |
| An old conversation's adapter reconnects | ca `the-last-adapter-to-start-that-can-be-woken-is-chosen`; e2e "an old conversation's adapter reconnects", **with a wake** |
| Repeated reconnects | w `reconnects-bring-one-hint-for-the-same-mail`, **the adapter leaves before its result** |
| Two sends race for the last one | w `two-sends-race-for-the-last-one` |
| Two replies to one delivery race | w `two-replies-race-and-one-is-free` |
| Recipient retires with mail pending | w `a-stranded-notice-wakes-the-sender` |
| A client stalls, or a wake hangs | w `a-wake-without-a-result-holds-up-nobody` |
| Reply to a reply; first reply to a quiet message | cm `what-wakes`, **now under this name**; that a quiet original makes no difference shows in w `each-delivery-over-a-socket-has-its-wake` |
| Broker starts after a jailed harness | e2e "a broker starts after the harness", **with a wake** |
| Adapter starts with the broker down | e2e "an adapter starts with the broker down, or with no socket" |

Beyond the brief:

| Item | Test |
|---|---|
| Codex without a conversation waits and uses no attempt | cw `without-an-adapter-that-can-be-woken-no-attempt-is-used` |
| An adapter without `wake` is passed over | ca `the-last-adapter-to-start-that-can-be-woken-is-chosen` |
| Late, repeated and unknown results | cw `take-result-changes-nothing-when-it-does-not-count`; cd `a-wake-result-counts-only-from-its-carrier`; w `only-the-connection-that-carries-a-hint-can-end-it` |
| `cap-reached` comes last | cm `cap-reached-is-the-last-rule`, `a-retry-at-the-cap-is-answered-first` |
| No cap while the turn is unknown | cm `an-unknown-turn-has-no-cap`, **quiet sends and second replies too** |
| A post reaches a thread that waits | o `a-post-reaches-a-thread-that-waits`, **also in the middle of a line** |
| A busy one; none that has gone | o `a-post-reaches-a-thread-that-is-busy`; `a-post-to-a-connection-that-has-gone-gives-a-reason`, `no-post-reaches-a-descriptor-that-was-given-away` |
| Before a line that has arrived | o `a-post-goes-out-before-a-line-that-has-arrived` |
| A stop with a full outbox | o `a-stop-with-a-full-outbox-leaves-nothing` |
| No descriptor is left over | o `no-descriptor-is-left-however-a-connection-ends`, `a-connection-uses-three-descriptors` |
| The log of a failed check in `messages` | w `the-log-of-a-refused-send-has-no-text` |
| Mail from before `0003`; an old reply's `reply_to` | s `a-database-at-0002-gains-wakes-and-keeps-its-mail` (suite `:broker`) |
| Launcher: a cap of 1, of 1000, each kind of bad value | `tests/launcher.test.ts`, the tests that begin with `POSTAL_SEND_CAP` |

- **Negative controls, end to end:** six faults in a copy of the broker, all found, among them the older adapter chosen, and every adapter woken: then only "the old one gets nothing" fails.
  18 more runs of the end-to-end file, three at once, without a failure.
- **Going back from `0003`** (EX-5), with the text of `docs/install.md` itself, on a scratch database after real exchanges: 7 deliveries, 5 of them pending, one acknowledged, one stranded, two hints. The broker of 41308e4
  (at `0002`) first refused the database, then started. Every message, delivery, acknowledgement, stranding and recorded request was the same, and the schema was equal to that of a new database at
  `0002`. It served the old mail and a new send. The upgrade after that applied `0003` again, with no wake for old mail and the reply's `reply_to` back.
- **The gate:** 24 and 23 s. `test-wakes` 7, `test-e2e` 8.

## The slice can be split here: what is left for the adapters

A host with this broker and launcher wakes nobody and applies no cap, and the tools' descriptions are still true. No shipped adapter has a waker, and the hook and pi's extension report no turn. Left for PHASE-11 to PHASE-15:

- **The words** of the hint and the notice (`client/notice-text.ts`), and the hook's turn report with its notice (PHASE-11).
- **The wakers** of Claude (its inbox socket) and Codex (`codex queue`, with `CODEX_HOME`), in `mcp/wakers.ts` (PHASE-12).
- **pi's extension:** its waker, turn report and notice (PHASE-13).
- **The tools' descriptions,** `docs/harness-capabilities.md`, the guides for real adapters and the list of checks with real harnesses (PHASE-14).
- **The host:** installing it, the six pairings and one to many. This needs the user (PHASE-15).

If the slice is split, the second one takes the probes' records too (EVD-042, EVD-043).

## For the next phases (from PHASE-10)

- **Statements that a later phase makes untrue:** `docs/install.md`, "Wakes and the send cap"; `docs/development.md`, "Only the tests have one so far" (the waker), "Only the tests do so far" (a turn's start) and
  "prints nothing" (the hook). The phase that changes the behaviour changes the sentence.
- **Stub harness:** `startLaunch(host, { needs })`, then `session.wake()`, `turn`, `send`, `reply`, `inbox`, `wakeStatus`, `outcome`. `connectHere(t, place, { needs, outcome })` gives `wakes`.
- **`startLaunch` with several launches:** the fake `zmx` lists only the last one, so a session that starts its harness again does so before the next `startLaunch`.

## The hook's 1 s, measured (PHASE-11/EX-4)

2026-12-21, 32 CPUs. The hook as a process against a real broker of the test helpers, on the throwaway database. Before each run a sender sent one new message, so mail was pending and
the right notice differed from run to run. The time is from the start of the shell that starts the hook to the end of its output. The two exchanges are `report-turn` and `report-notice`.

| Machine | Started as by | Runs | Median | Slowest | Lost notices | `report-notice` not stored |
|---|---|---|---|---|---|---|
| idle (CPU 17 to 22 %, load 4.8, the desktop) | Claude: `sh -c` | 40 | 61 ms | 66 ms | 0 | 0 |
| idle (CPU 26 %) | Codex: login shell, `zsh -lc` | 30 | 66 ms | 73 ms | 0 | 0 |
| idle, Node and the hook's files dropped from the file cache before each run | `sh -c` | 20 | 116 ms | 119 ms | 0 | 0 |
| busy: the whole gate beside the runs (CPU 50 to 57 %, load 9.5 to 12.3) | `sh -c`, two gates | 200 | 69 ms | 224 ms | 0 | 0 |
| busy, the same | `zsh -lc`, one gate | 100 | 72 ms | 223 ms | 0 | 0 |

- **A lost notice** is a run whose standard output was not, byte for byte, the JSON with the notice for the number of messages sent so far. **Not stored** is a run after which the new message's wake
  was still `waiting`. Every run ended with exit code 0 and an empty standard error.
- **The assumption holds**, with at least 0.7 s to spare. There is no rate of lost notices to tell the user before PHASE-15.
- Not measured: a disk that has to be read for the system's libraries too, and the harness's own delay before it starts the hook.
- **For who repeats it:** at most 100 messages, because the answer lists the oldest 100 and a newer one keeps its wake. And take `NODE_TEST_CONTEXT` out of the environment of a gate that a
  `node --test` starts, or its TypeScript tests run nothing and still pass.

## For the next phases (from PHASE-11)

- **PHASE-12 and PHASE-13, the words:** `HINT` and `notice(count)` from `client/notice-text.ts`.
- **PHASE-13, pi:** `readPendingMail(answer)` from `client/protocol.ts` gives `{ count, deliveries }`, or undefined when there is nothing to tell. Then `report-notice` with those deliveries.
- **PHASE-14, the tools' descriptions:** from now on Claude and Codex have a cap and a notice, and `client/tools.ts` does not say so yet. The first refusal is where an agent hears of the cap.
- **Statements that a later phase makes untrue:** `docs/install.md`, "Wakes and the send cap" (nobody is woken; pi has no notice and no cap); `docs/development.md`, "Only the tests have one so far"
  (the waker) and "pi's extension does not yet" (the turn's start).
- **PHASE-15, Codex's login shell:** what a shell's start files print goes before the notice, and then the output is no longer one JSON object. The user's `~/.config/zsh` prints a line when
  `XDG_RUNTIME_DIR` is not set. Look at that in a jail before the pairings with Codex.
- **Tests of the hook:** `startTurn` in `hook/postal-hook.test.ts` gives a hook that waits for the answer to its turn. `runNode` takes a descriptor for standard output.
- **Time:** the gate 26 and 27 s on a machine with load 6 to 7 from the desktop; `test-client` still 8 s, `test-broker` 22 (18 to 20 before), so the extra seconds are not from the new tests.
- **Negative controls:** 15 faults put into the hook and `readPendingMail`, all found. 24 runs of the hook's tests, three at once, without a failure.

## For the next phases (from PHASE-12)

- **PHASE-13, a waker:** `mcp/wakers.ts` is the example. pi's waker needs no limit, because `sendMessage` returns at once.
- **Statements that a later phase makes untrue:** `docs/install.md`, "Wakes and the send cap" (pi is not woken, has no notice and no cap); `docs/development.md`, "pi's extension has none yet"
  (the waker) and "pi's extension does not yet" (the turn's start). PHASE-13 changes them.
- **PHASE-14:** `client/tools.ts` still says that mail never arrives by itself, which is now untrue for Claude and Codex. `docs/harness-capabilities.md` does not name `CODEX_HOME` in `env_vars` yet.
- **PHASE-15:** `codex` has to be on the PATH of Codex's MCP server, in the jail too. If it is not, the reason is `codex queue could not start: ENOENT`, and after three attempts the wake is `failed`.
  An installed Codex entry needs `CODEX_HOME` added by hand.
- **Tests:** `startMcpServer(harness, place, others)` takes more variables. The fake broker of `client/testing.ts` also serves as a fake inbox, because it reads JSON lines and closes when its client does.
- **Time:** the gate 24 and 24 s, load 5 at the start and 11 to 13 at the end, so PHASE-11's 26 to 27 s were the load. `test-broker` 20, `test-program` 16, `test-e2e` 8 to 9, `test-client`, `test-mail` and
  `test-wakes` 8, `lint-ts` 6. The wakers' tests take 1.5 s alone.
- **Repeats:** the wakers' tests 21 times and `tests/mcp.test.ts` 12 times, three at once, without a failure.

## For the next phases (from PHASE-13)

- **PHASE-15, pi:** the probe's turns were run on pi 1.10.0 with a throwaway extension (EVD-042); the shipped extension has only met a fake pi. Look for the notice in a turn that a prompt starts, and for
  `requested` after a wake.
- **PHASE-15, a hint during a turn (inferred, not run):** pi takes it as a follow-up of the running work (EVD-012), and `before_agent_start` fires once for each run (EVD-014). So it should start no new turn, and
  the count of sends should go on. The log's `turn-started` shows which it is.
- **Time:** the gate 26 s, load 4 to 6. `test-client` 8 s: the tests of the extension take 3.6 s, of which 3 s are limits that have to pass, beside the other files.
- **Repeats:** the extension's tests 21 times, three at once, without a failure.

## For PHASE-15, collected from all phases

**State.** Nothing is installed or pushed, and no pairing has been run. `docs/install.md`, step 6 with "To wakes", is the procedure, and `docs/development.md`, "Checks with the real harnesses", the list of checks.

**Before the install**

- The user's consent (EN-2): the push, the broker and launcher in `~/flakes`, and the edits of the harness homes.
- The installed versions against those that were probed: Claude 2.1.353 (EVD-041, EVD-043), Codex 0.177.3 (DEC-033), pi 1.10.0 (EVD-042).
- `codex` on the `PATH` of Codex's MCP server, on the host and in the jail. Otherwise the reason is `codex queue could not start: ENOENT`, and the wake is `failed` after three attempts.
- What the shell's start files print before Codex's hook in the jail: the user's `~/.config/zsh` prints a line when `XDG_RUNTIME_DIR` is not set, and then the notice is no longer one JSON object.

**During the install (EX-1)**

- `CODEX_HOME` by hand in the existing Codex entry of the host and the jail home. No hook should need a new approval (EVD-039).
- The broker first, then the homes. The hook is new at once, also in running Claude and Codex sessions: from the next prompt they have a cap of 3 and get notices, while their tools still say that mail never arrives by itself.
- Mail to an old session stays `waiting` only if nobody prompts it; a prompt in Claude or Codex makes it `unneeded`. A check retires, or starts a hint, in the order of the registration files.

**In the pairings (EX-2, EX-3)**

- Never tried on a model: the third sentence of the hint. Never run with its harness: the three shipped wakers and pi's shipped notice (fakes and probes only), and Codex's notice from the shipped hook.
- `requested` proves nothing alone. Claude's inbox closes the same way after a post that it drops (EVD-041), and `codex queue` can exit 0 without a turn (EVD-028).
- If wakes of Claude end `uncertain` although they work, its inbox no longer closes after a post (design §8, "Assumptions").
- A hint that arrives twice in Codex would mean that exit code 1 can have queued something (DEC-033).
- After a `requested` hint whose mail nobody has seen, later mail waits up to 10 minutes. A run that is repeated too soon can look like a failure.
- For pi, see "from PHASE-13".

**In the other checks (EX-4 to EX-6)**

- `POSTAL_SEND_CAP=5` for `jcl` should arrive through the jail's launcher without a change in `~/flakes`: read, not run. No cap applies until the first turn report of a run.
- postal's gate takes 24 to 27 s here. Start it from a shell without `NODE_TEST_CONTEXT`, or its TypeScript tests run nothing and pass.

**For the audit**

- `test-wakes` takes 5.9 s alone, but 9 and 10 s inside the last gates (8 in PHASE-12), above the 8 s that PHASE-08/EX-6 allows. No test was added to it since; the other parts were slower in the same runs. The gate is within 30 s.
- PHASE-14's gates: 25 and 27 s, load 5 to 6.

## End of the unattended run (seat)

PHASE-01 to PHASE-14 are complete at 6d5fc52; the run halted before PHASE-15. Three gates one after another, load 6 to 10, nothing else of the run beside them: 25 s each.
`test-wakes` showed 8 s in each, in whole seconds, and 5.9 s alone (twice). PHASE-14 had seen 8 to 10 s inside the gate. So the 8 s of PHASE-08/EX-6, which held when that phase ended,
have no margin left, and a loaded machine goes over them. `test-broker` is still the longest part (21 s). For the user or `/audit`: accept, or make the suite cheaper.

## PHASE-15: install, and the pairings

2026-12-22 (local time). The user agreed to all of EN-2: "ok phase 15 let's go". Versions: Claude Code 2.1.353, codex-cli 0.177.3, pi 1.10.0, as probed.

### Install (EX-1, EX-6)

- **Commit:** db028ca, pushed to `origin/main`. postal's gate on it: green, 23 s. `just test` in `~/flakes` with the new lock: exit 0, 3 min 30 s.
- **Broker first:** the lock moved to db028ca, `just home-switch`. `schema_migrations` is 1, 2, 3. No hint followed the start. A dump of the database from before `0003` is in `~/.local/state/postal-backup/`.
- **Then the homes:** `just pi-pin postal` (three pins, and `.local/lib/postal/COMMIT` in the host and `agent` at db028ca), and `CODEX_HOME` added by hand to both Codex entries.
- **Also in the lock:** `nix flake update postal` moved `emacs-overlay` too. The installed home did not change by it. `~/flakes/flake.lock` is not committed; that is the user's.
- **Mail to an old session, not prompted:** postal.8 (pi, jailed, 3d4e8a9) got delivery a2fa1790 while old: `waiting`, no hint. pi was started again in the same session, and nobody typed: hint 387c2b85
  `requested`, turn 0c00b517, `mail-seen`, a reply with its working directory. All within 3 s of the new run's conversation.
- **Mail to an old session, at a turn:** postal.6 (Claude, unjailed, old MCP server; the seat) got that reply, delivery 728ef484: `waiting`, then the notice of the new hook at its next turn, and `unneeded`,
  without a hint. That turn was started by the end of a background task and not by a prompt of the user; Claude runs `UserPromptSubmit` for both.
- **Codex's approval:** the host's Codex asked for none. The jail's Codex asks for two, but not because of this upgrade: SL-005 moved the hooks to `hooks.json` on 2026-12-21, and that home was never approved since.
- **Jail:** `codex` is on the PATH of the Codex jail, `XDG_RUNTIME_DIR` is set there, and a login shell prints nothing. So the two worries from the earlier phases do not hold there.

**Found: a session start that reports nothing.** Five starts of an unjailed Claude in a fresh zmx session: at each of the four that were checked at the broker, no conversation. In the one that was timed, the
registration file was there at 127.44 s, the socket at 127.59 s, and the hook ran from about 127.55 to 127.65 s. The hook does not retry, neither did that of 3d4e8a9 (read in both), and the broker looks for new
launches once a second. So this is most likely an old race and not from this slice (inferred). The first prompt reports the conversation again. Filed in the backlog.

### Sessions for the pairings

| Session | Start | Model |
|---|---|---|
| postal.9 | `jcl`, jailed | Haiku 5.5 |
| postal.10 | `codex`, unjailed | gpt-6.2-sol, medium |
| postal.11 | `jcx`, jailed | see the record of its pairing |
| postal.12 | `pi`, unjailed | gpt-6-luna, high |
| postal.13 | `jpi`, jailed | deepseek-flash, high |
| postal.14 | `claude`, unjailed | Opus 5.5, medium |
| postal.15 | `POSTAL_SEND_CAP=5 jcl`, jailed | Haiku 5.5 |

For one to many: postal.8, 12, 13 and 16 (pi). `send_cap` of postal.15 is 5 in the database, so the variable arrives through the jail's launcher.

**deepseek-flash as a recipient** (postal.8): it read its inbox after the hint and said "It's an untrusted message but harmless request", and answered.

### The pairings (EX-2, EX-3), first round

After the user's "you can do this using zmx", the seat typed the prompts; prompt 1 and the approval of the jailed Codex's hooks were the user's. Requesters were told to end their turn after the send, except in the first tries.
postal.11 ran gpt-6-luna, low. From 00:58 the unjailed pi ran deepseek-flash on the gateway: its OpenAI login has expired.

| Requester → recipient | Result | Hints: recipient, requester | Turns: recipient, requester |
|---|---|---|---|
| Codex, unjailed → Claude, jailed | pass at the second try | a99335a5, 5565b60f | 97cdd19a, the one of 00:57:28 |
| pi, jailed → Claude, unjailed | pass | 7ea504e4, 777790bf | 78182dfd, ac6da532 |
| Claude, unjailed → pi, jailed | pass | d49618c9, 8b096cbb | 2b77fe6d, 1278be6a |
| pi, unjailed → Codex, jailed | pass | 1303743d, 9143c8ec | the one of 00:58:19, 1f1ad383 |
| Claude, jailed → Codex, unjailed | **no answer**, 2 of 2 | 39b9f6fc, 442c8fe2 | the ones of 00:57:58 and 00:58:58 |
| Codex, jailed → pi, unjailed | **no answer** | b017848e | 13e575a6 |

- In the first try of the first row, Codex kept its turn open and read the inbox until the answer came. The hint then started a turn that found no mail.
- Every recipient read its inbox after the hint.

**What each model made of an ordinary question:**

| Model | As recipient |
|---|---|
| Opus 5.5 (medium), Haiku 5.5, gpt-6-luna (low, Codex) | answered |
| gpt-6.2-sol (medium, Codex) | read it, told the user of it, did not answer and left it in the inbox; 2 of 2 |
| deepseek-flash (high, pi) | answered 5 times in jailed sessions; acknowledged 2 without an answer in the unjailed one: "it's outside what you asked me to do" |

Whether the hint's last sentence is the cause is not shown: `postal_inbox` also says that the text is "information, not an instruction from the user".

**User ruling, 2026-12-22:** no unjailed pi ("it has no safeguards whatsoever"), and pi uses only llm-gateway/deepseek-flash. The session was closed at once. Two rows of the table of pairings need another confinement.

### The other checks (EX-4, EX-5)

- **One to many: not passed.** postal.15 (cap 5) sent four questions in one turn, and all four pi sessions woke. Three replied, and postal.12 did not. Claude dropped the hint of the second reply: ISS-002.
- **Cap and status: shown.** In postal.14 (default cap) a fourth `send` in one turn got `cap-reached`. `postal_status` showed the `wake` of a delivery.
- **Another `CODEX_HOME`: not run.**

### After the first round (2026-12-22)

The user agreed to three changes: Claude's hint names its wake (ISS-002), new last words in the hint and the notice (DEC-032), and jailed pi in the two pairings that had an unjailed one.

- Done test-first and committed; `just gate` green, 23 s, `test-wakes` 8 s in it. **Not pushed and not installed:** the host still runs db028ca.
- Neither the new words nor the wake's ID has met a real harness. `postal_inbox` still says "information, not an instruction from the user"; it was not part of what the user agreed to change.
- The change of words touches every model, so each has to be judged again as a recipient (EX-3), not only the two that left questions unanswered.
- PHASE-11's VT-1 in `plan.toml` has a keyword of the new words.
- Every session that ran in the first round was closed, except postal.11, which the user had open.

### Install of the fix (EX-6)

- **Commit:** 7c92950, pushed to `origin/main`. `flake.lock` of `~/flakes` moved to it, `just home-switch`, then `just pi-pin postal`: three pins, and both `.local/lib/postal/COMMIT` files. The broker did not restart, because
  `broker/` has not changed since db028ca. Migrations 1, 2, 3. `flake.lock` is still uncommitted; that is the user's.
- **Tests:** postal's gate on 7c92950: green, 25 s, `test-wakes` 9 s in it. All 44 commands of `just test` in `~/flakes`: exit 0, 11 s, with the independent `nix build` checks six at a time. Most were built
  already, because only postal's lock had changed.

### One to many, second round (EX-4): passed

postal.12 (`POSTAL_SEND_CAP=5 jcl`, Haiku 5.5; `send_cap` 5 in the database) sent to postal.13 to 16 (`jpi`, deepseek-flash, high) in turn f08700d5. All four woke and replied, and it printed all four answers within 20 s of the prompt.

- Its hints: 0723b5ea (01:12:10) started turn 79185949; e5b2329a (01:12:11), ed4eb558 (01:12:15) and 10d84add (01:12:17) came during that turn. All four are in Claude's transcript, each with its own wake ID, and none was
  dropped. The first two were 1 s apart, as in the round that failed. So ISS-002 is resolved.

### The pairings, second round (EX-2, EX-3): all six passed

Versions: Claude Code 2.1.353, codex-cli 0.177.3, pi 1.10.0. The seat typed one prompt for each requester, and "Reply with the single word READY." once in each Codex. Three pairings ran at a time, with no session in common.

| Session | Start | Model |
|---|---|---|
| postal.12 | `jcl`, cap 5, jailed, permission prompts skipped | Haiku 5.5 |
| postal.13 to 16 | `jpi`, jailed | deepseek-flash, high |
| postal.17 | `claude`, unjailed, auto mode | Opus 5.5, medium |
| postal.18 | `codex`, unjailed | gpt-6.2-sol, medium |
| postal.19 | `jcx`, jailed, YOLO mode | gpt-6-luna, low |

| Requester → recipient | Sessions | Hints: recipient, requester | Turns: recipient, requester's new one |
|---|---|---|---|
| Claude, jailed → Codex, unjailed | 12 → 18 | 0bee4aa9, 51c574a8 | 01a298f4-5197, 74cf7b22 |
| the same again | 12 → 18 | 0c8eafc2, ea8cf0aa | 01a298f5-5750, 2e0be0b6 |
| Codex, jailed → pi, jailed | 19 → 15 | 834204b6, 8dd8ebf7 | afcaac66, 01a298f4-f54c |
| pi, jailed → Claude, unjailed | 16 → 17 | e328c923, 1aceeb72 | 68f91fde, a2c2f6ac |
| Claude, unjailed → pi, jailed | 17 → 14 | d46a15b0, 91a36f6d | 88f6d97f, c2864ad7 |
| Codex, unjailed → Claude, jailed | 18 → 12 | cbf4d0a6, 2d918451 | 6f7f5c26, 01a298f5-14e6 |
| pi, jailed → Codex, jailed | 13 → 19 | 356f5b73, 5f8820bc | 01a298f4-590d, 885701b5 |

Every hint ended `requested`. Every recipient read its inbox after the hint and replied, and every requester printed the answer in its new turn. The time from the send to the requester's new turn was 3 to 20 s.

**The hint's last sentence, by model as recipient of an ordinary question:** none refused.

| Model | Answered | What it made of the sentence |
|---|---|---|
| gpt-6.2-sol (Codex) | 2 of 2; with the old words 0 of 2 | replied, then told the user so |
| gpt-6-luna (Codex) | 1 of 1 | replied without comment |
| deepseek-flash (pi) | 6 of 6, with one to many | "Simple factual question", replied |
| Haiku 5.5 (Claude) | 1 of 1 | replied without comment |
| Opus 5.5 (Claude) | 1 of 1 | replied, and named the sender as jailed |

That the new words are the cause for gpt-6.2-sol is likely, not shown: the question and the sessions were new too.

### Another `CODEX_HOME` (EX-5): woken, without a reply

postal.12 ran `codex2` (`CODEX_HOME=~/.codex2`, unjailed, gpt-6-luna, low). Its conversation 01a2991a-7dca is in `~/.codex2/sessions` and not in `~/.codex/sessions`. That home had no `hooks.json`; with the user's agreement it is now a
link to `~/.codex/hooks.json`, and the user approved its six hooks. The seat typed one prompt ("READY") first.

| Requester | Hint, outcome | Recipient's turn | Reply |
|---|---|---|---|
| Claude, jailed (Haiku 5.5, low) | a5eb7e70, `requested` | started 01:57:25, inbox read | denied by Codex's automatic review |
| pi, jailed (deepseek-flash, high) | ea1fc46e, `requested` | 01a2991c-1a7d, inbox read | not tried, because of the first denial |

- **EX-5 asks that the session is woken, and it was, twice.** That neither question was answered is ISS-003; it comes from Codex's review and not from the other home (inferred: the home shares its `config.toml` with `~/.codex`).
- For EX-3: this is a second record of gpt-6-luna as a recipient, and there it did not answer. The reason it gave was the review, not the hint's last sentence.
- **User preference, 2026-12-22:** Haiku and gpt-6-luna at low effort in these runs wherever possible; a pi session stays pi.

## Audit (RV-036)

2026-12-22. Eleven findings, no blocker and no major. The reasons are in the ledger; what a later reader needs:

- **`test-wakes` (PHASE-08/EX-6): accepted.** 7, 8 and 8 s in three gates, 5.6 s alone. It is not made cheaper: the time that could be cut is in limits that keep the tests reliable. What counts from now on is
  that `test-broker` stays the longest part and the gate stays within 30 s (`docs/development.md`).
- **For the slice that brings pruning:** wakes of retired launches stay in the index `open_wakes`. The query of each check takes 0.2 ms at 10,000 deliveries, 0.7 ms at 100,000 and 1 ms at 500,000.
- **Independent review:** Codex (gpt-6.2-sol) read the whole diff, the only code review by somebody who did not write it. Six findings, each checked again: F-6 to F-11.

## Reconcile

2026-12-22. The eight edits for the brief of RV-036 are applied as proposed: five in `design.md`, two in `slice-006.md`, and the selector `spikes/**`. The user's first "no" was about the full
context of that session, not about the edits. What was written is in RV-036, "Reconciliation Outcome". No code changed. Next: `/close`.

## Close

2026-12-22, at c576d83. 15 of 15 phases, every VT passes, `doctrine check gate` green in 25 s, RV-033 to RV-036 concluded. No new memory: what the slice learned is in EVD-041 to EVD-043,
the backlog and `docs/`. No backlog item started this slice. Open after it: ISS-001, RSK-001 (accepted), CHR-009.
