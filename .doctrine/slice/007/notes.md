# SL-007 notes

## Harvest
<!-- single-copy: updated in place each harvest; ids only, never restated content -->
fresh-as-of: 2026-12-22 · ready (plan reviewed; phase sheets materialised) · after 88ab540

### Produced
- scope (6838413, 18ae3cc, revised again against the decisions); research artefact `research/research.md` (gitignored)
- DEC-035, DEC-036, DEC-037, DEC-038, DEC-039, DEC-040, DEC-041, DEC-042; DEC-035 supersedes DEC-018
- ASM-001
- design run dr-01a29ae6…: inquiry done (inq-1..11), sufficiency accepted, drafting-ready attested by postal.15 (rev 26)
- design.md sec-1..9 (adopted rev 46 after RV-038 repairs; all attested and design accepted by the user, locked rev 51); 24 design-target selectors recorded (draft.selectors discharged, rev 33); stage reviewing at rev 40

- plan.toml (15 phases; order 1–4, 15, 5–14), plan.md, commitment-ledger.toml (188 rows, 59 proofs, needs edges, one realisation variance on C-178)
- RV-039 (commitments, 5 findings) and RV-040 (sequencing, Codex gpt-6.2-sol, 20 findings): all verified, done

### Learned
- ISS-004, found while running this design: a pre-spawned Claude Code session took this launch's identity
- Gate measured 2026-12-22: 23 s; `test-broker` (19 s) is the critical path

### Open
- RV-037 done: 12/12 findings verified by postal.14 (responder label orrery.54, answered by postal.15)
- RV-038: F-4 and F-5 (route control, answered) are transcribed: F-4 on PHASE-02/EX-1, EX-2, PHASE-03/EX-4, PHASE-05/EX-2, EX-4; F-5 on PHASE-04/EX-2, PHASE-07/EX-2, EX-3 (table in plan.md). RV-039's reviewer confirmed each criterion fails against the named incorrect candidate. Their raiser verify on RV-038 is still outstanding (await raiser). postal.14's oversized live-agent list is PHASE-05/EX-6.
- Further review pass (written 2026-12-22, after RV-038's last pass): none needed before lock. RV-037 (12) and RV-038 (24, three reviewers) cover the design. A third prose pass would probe the same seams again: the tail stream (savepoint, publish under the state lock, subscriber bound), CLI liveness and reconnect, and name and prefix resolution. Those are settled by the tests sec-9 names, not by more prose, and the plan places them early.
- DEC-040 wording ("published with the effects" vs sec-5's "after the commit, before the lock is released"): amendment proposed; user locked without ruling on it, so DEC-040 is unchanged and the design's refinement note stands
- ASM-001, held (PHASE-14/EX-4)
- Design sec-9's 'test-human through tests/relay.ts' is met by the Lisp lost-commit pattern instead (variance on C-178); the relay is used end to end for cap (PHASE-13/EX-6)
- PHASE-05 interim: cap/queues/thread/tail answered wrong-socket until their phases (RV-040 F-18, F-20)
- ISS-004

## User rulings

- 2026-12-22: the notification (`notify-send -u critical`) is the main need; a thread view is in scope; the body is an argument (zsh `C-x C-e` edits);
  one slice, no split. `tail` may become its own chore if it is more than a session.
- 2026-12-22: the notifier command defaults to `/run/current-system/sw/bin/notify-send`.
- 2026-12-22: escaping is likely to want tuning in use (ASM-001).
- Each design question was ruled by the user; the basis is in the design run's journal.

## Implementation run

Started 2026-12-22 with `/super-orchestrator`, in the main worktree, on `main`, from cf5a2f5. Each charter points here.

- **Range (user, 2026-12-22):** PHASE-01 to PHASE-13 in `plan.toml`'s array order: 01–04, 15, 05–13. The run halts before PHASE-14 (its EN-2 needs the user:
  `~/flakes` update, broker restart, migration 5 on the service DB after CHR-009's backup).
- **Gate time (user, 2026-12-22):** over 30 s is logged in the Autonomy log and the run continues. This replaces the halt-and-`/consult` of PHASE-07 EX-5 and
  RV-040 F-16 for this run. No test is dropped to save time. Record the gate's time in each phase sheet as the plan asks.
- **Host gate:** `just gate`, from the repository root. Baseline at cf5a2f5: green in 24 s of the 30 s budget. It reports over budget and does not fail for it, so
  read the time. Never run it while a pi worker edits.
- **quotient forms:** rebuilt 2026-12-22 with `~/flakes/bin/dev-envs-forms` (the old ones predated `shellcheck` in `dev-tools`) and approved by the user.
  `read` cannot write to the checkout. `implement` can, and passes **every** gate recipe, `lint-sh` included; full gate green there in 22 s. No sandbox-only test
  failures. `/run/current-system/sw/bin/notify-send` is absent in the forms (present on the host); tests set `POSTAL_NOTIFY` blank or to a recorder (PHASE-07
  EX-5), so no test may rely on that path or raise a real notification.
- **Workers (user, 2026-12-22):** pi by default; Sonnet or Opus where the task earns it, each spawn with its reason logged.
- **Other writers:** another session works on SL-008. Its files (`.doctrine/slice/008/`, DEC-043…048, `.doctrine/backlog/idea/`, ISS-005) are not ours: never
  commit, revert or edit them. Commit by path only.
- **Open, not this run's:** DEC-040 wording (reconcile REV); ASM-001 held to PHASE-14; ISS-004 (watch at PHASE-14); RV-038 F-4/F-5 raiser `verify` (not the
  responder's act).
- Background tasks are on: a spawned agent wakes its parent by a notification.

### PHASE-01 result

- Gate green, 24 s of 30 (test-broker 20 s critical path; test-human 3 s). Suites: human 58 checks, broker 1354, mail 747, wakes 969, program 63,
  core 8370; all pass.
- Workers: pi `implement` ×2 (tests, then code), about $0.15; no Claude spawn. pi's tests had a weak scope control (another's delivery hidden past
  the limit of 6): I added assertions. pi's code left a `lint-lisp` warning in the test file, which I fixed.
- Negative controls: the prefix read without its recipient scope fails 2 checks; without its limit of 6, 1.

### PHASE-02 result

- Gate green, 26 s of 30 (test-broker 21 s). Checks: core 11030, human 66, broker 1354, mail 747, wakes 969, program 63; client 564 tests.
- Workers: pi `implement` ×4 (Lisp tests; Lisp code; examples, example tests and the real-socket witness; TypeScript), about $0.33; no
  Claude spawn. No miss needing a re-run.
- Negative control: `wrong-socket` that closes fails the closes table and the real-socket test (2 + 2 checks).
- Watch at PHASE-08: `protocol/examples/valid-answers/event-message.json` fields were written before `fact-events`; check against §5.

### PHASE-03 result

- Gate green, 25 s of 30 (test-broker 20 s, test-program 15 s). Checks: core 11192, human 66, broker 1354, mail 751, wakes 969,
  program 63; client 566 tests, e2e 145.
- Workers: pi `implement` ×3 (core tests; core code, stopped at its request ceiling after the code was in; shell, examples, TypeScript),
  about $0.57; no Claude spawn. pi's tests had three unquote/helper bugs (a backquoted `format` left unevaluated twice, the wrong
  effect accessor, a wrong helper key), which I fixed; pi's code hand-wrote keyword constructors duplicating `defstruct`'s and
  duplicated `decide-mail` in `decide-human`: I removed both (`mail-decision`, `stamped-by`).
- Negative controls: `wakes-p` true for `human` fails 12 core checks and the real-broker `mail-to-human` test; a resolution that
  picks the first of two holders fails `ambiguous-name` (2 checks).
- For PHASE-05: the shell must build `candidate`s (time, other party) for every prefix read, and set `follows-known-p` when
  `follows` resolves to one candidate (the core takes it from the reads).

### PHASE-04 result

- Gate green, 25 s of 30 (test-broker 20 s). Checks: core 11337, human 70, broker 1354, mail 751, wakes 969, program 63; e2e 145.
- Workers: pi `implement` ×2 (tests; code), about $0.23; no Claude spawn. I simplified the `:notify` clause and made `decide-cap`'s
  refusals name the launch by its ID (the state's), not the request's text, which may be a name.
- Negative controls: `notify-arguments` without `--` fails the F-5 test (2 checks); `carry-out` without `:notify` fails the
  `:human` test of mail to human on a broker without a notifier.

### PHASE-15 result

- Gate green, 24 s and 25 s of 30 (test-broker 19-21 s). Checks: core 11337, human 70, broker 1354, mail 751, wakes 969, program 63;
  e2e 145. Same counts as PHASE-04: no expectation changed (VA-1).
- Workers: pi `implement` ×1, about $0.07; no Claude spawn. Opus review not spent: the socket-server diff is a rename (owner,
  `listener`, `listeners`, `find-listener`) with no change to what is under the lock or to the listener lifecycle; `commit-change` is
  `change-launch`'s body moved, `store-change` folded in. I reverted pi's one behaviour change (the too-many-connections text, "a
  launch" → "an owner"), dropped a speculative `error` branch for non-launch owners, and undid line wraps it made to satisfy my
  over-broad done-check grep.
- Negative control: effects carried out for owner NIL instead of the memory key fails 69 broker checks.
- For PHASE-05: `open-launch-socket` still finds a directory only for a launch owner (`launch-directory`); the human/admin paths and
  `listen-in`'s fixed `*socket-name*` are PHASE-05's. `commit-change` carries effects out for `memory-key` as owner, so
  `change-as-human` passes NIL and its effects must need no owner (`:answer`, `:notify`), or PHASE-05 widens the signature.
  `owner-text` and `listener-owners` are exported from `socket-server`.

### PHASE-05 result

- Gate green, 25 s of 30 (test-broker 21 s, test-human 7 s). Checks: core 11337, human 294, broker 1354, mail 751, wakes 969,
  program 63; e2e and client pass.
- Workers: pi `implement` x2 (T1 store candidates, `read-human-agents`, `socket-place`; T2 contract tests VT-1..VT-5), about
  $0.29. pi's third run (T3, broker code) failed at once: the deepseek-flash gateway answered 402 Insufficient Balance (friction
  recorded). T3 went to a Sonnet `capsule-worker` (reason: pi unavailable; close adherence to spec and contract tests). Opus
  `capsule-worker` reviewed the trust boundary (reason: new sockets and the human's authority; charter asked for it): no
  blocker or major; 5 minor.
- Misses: pi's T2 test passed `'()` to `ask` (`null:null` JSON); opening human/admin before the launches broke two helpers that
  counted every `open-launch-socket` (`check-test` `steps-of-check`, `requests-test` `a-stop-waits-for-every-change`): I fixed
  the call, gave `with-held-call` a `:when` argument filter, and made `steps-of-check` skip keyword owners. I made
  `change-request` an `etypecase` (admin never reaches the human path).
- Review findings settled: reply/ack `not-yours` on the human socket untested → test added; runtime directory owner/mode not
  checked (pre-existing) → RSK-005; "a launch can have 64 connections" on human/admin → IMP-005; interim `wrong-socket` is the
  plan's (EX-2, RV-040 F-18) → accepted; `change-as-human`'s NIL effect owner is safe while the human's effects are
  `:answer`/`:notify` → accepted, watch at PHASE-06/08/09.
- Negative controls: resolving a name with `read-name-holder` (limit 1) fails VT-3 (5 checks); the interim refusal answered as
  `internal` fails both interim tests (1 + 2 checks).
- For PHASE-06: `not-served-yet` (`broker/broker.lisp`) lists `queues thread tail cap`; remove `cap` and replace its test
  `cap-on-the-admin-socket-is-wrong-socket-for-now-and-keeps-the-connection`. `change-request` has no admin branch yet. For
  PHASE-08/09: remove `queues`/`thread`/`tail` and replace `queues-and-cap-on-the-human-socket-...`. `socket-place` is exported.

### PHASE-06 result

- Gate green, 25 s of 30 (test-broker 21 s, test-human 8 s). Checks: core 11337, human 500, broker 1354, mail 751, wakes 969,
  program 63; e2e and client pass.
- Workers: pi `implement` x2 (T1 contract tests `broker/t/cap-test.lisp`; T2 code), about $0.12; no Claude spawn (small diff,
  no new concurrency: one `commit-change`). No miss needing a re-run. pi's T1 widened `store-test`'s `row` to `cap_override`
  so `column` can read it (two migration expectations gained `:cap-override nil`).
- Negative control: `cap-target` that ignores a second holder fails the refusals test (3 checks).
- Effects for owner NIL (PHASE-05 watch item): `decide-cap` leaves memory as it is and gives only `:answer` effects, so the admin
  path is safe with memory-key NIL.
- For PHASE-08/09: `not-served-yet` lists `queues thread tail`.

### PHASE-07 result

- Gate green, 25 s before the review fixes and 27 s after, of 30 (test-broker 21 s, test-program 18 s, test-human 10 s). Checks:
  core 11337, human 583, broker 1354, mail 751, wakes 969, program 84; client, e2e pass.
- Workers: pi `implement` x4 (T1 Lisp contract tests and the broker-process fixture; T3 TypeScript fixture in parallel; T2
  code; T4 review fixes), about $0.26. Opus `capsule-worker` reviewed the diff (reason: thread, bounded queue, child timeouts and
  reaping; charter marked it earned): no blocker; 2 major, 7 minor.
- Misses: pi's T1 declared `log` ignored and then used it (lint warning; fixed). pi's T2 passed the raw `write-log` to the
  notifier (bypassing the log lock) and reached `broker-notifier` with `::`: I exported `broker-notifier` and pass a `log-line`
  closure; I folded run-entry's three reap-and-log branches into one log, the `unwind-protect` reaping.
- Review findings settled (all fixed in T4): no test of the broker wiring (blank logged once; SIGTERM with a hung notifier leaves
  no child) → tests added; FIFO untested → test added; stop test passed with SIGTERM → recorder ignores TERM; grandchildren
  survived a kill → the process group is killed; `notify` after stop queued → returns; drop logged under the mutex → logged
  after release; a signalled child logged as an exit status → `killed by signal N`; `notify-command` trimmed inconsistently →
  trimmed once; the no-replay test proved absence by a sleep → sentinel entry. Accepted: a non-`error` condition ends the thread
  (the `unwind-protect` still reaps; the broker then drops with a log line).
- Negative controls: a notifier without `"--"` fails 4 `:human` tests (both exact-argv ones among them); a `notify-command` that
  accepts a relative path fails 4 `:program` checks; `stop-broker` without `stop-notifier` fails `sigterm-kills-a-hanging-notifier`.
- TestHost: `startBroker({ notify })` passes `POSTAL_NOTIFY` blank unless given; `TestProcess.environment` exposes the child's
  environment; `client/testing.ts` starts no Lisp broker (a Node fake), unchanged.

### PHASE-08 result

- Gate green, 24 s of 30 (test-broker 20 s, test-program 18 s, test-human 11 s). Checks: core 11501, human 896, broker 1354,
  mail 751, wakes 969, program 84; client, e2e pass.
- Workers: pi `implement` x4 (T1 core skeleton + VT-1 tests; T2 core code; T3 broker VT-2/VT-3 tests + the replaced
  human-test; T4 store reads and shell), about $0.45; no Claude spawn. Opus review not spent: the views are human-socket only
  (`read-request` admits `queues`/`thread` for `:human` alone), and the human is meant to see every address's mail (§8), so no
  read's scope narrows a caller; EX-1's read-only transaction is `set transaction read only`.
- Misses: pi's T4 built the answers (up to 960 KiB of JSON) under the state lock and folded `change-by-request`'s
  `:no-error` clause into its error handler (a failure noting an effect would have become `internal`): I moved shaping after
  the lock (`thread-reads`, `queues-view-reads`, `view-answer`, `answer-view`) and shared only `failed-request`. Named the
  shown limit once (`+queues-shown-limit+`). pi's T3 rightly read the stranded notice as the human's (its recipient), not on
  the old launch's thread.
- Carry-over: `event-message.json` lacked §5's `follows` and `reply_to`: added. The examples' `bytes` (35) did not match their
  32-byte text in `event-message`, `result-of-thread`, `result-of-queues`, `result-of-tail`: set to 32.
- Negative controls: the `--project` filter on the recipient's project only fails the F-4 test (4 checks); `read-thread`
  without the sent branch fails the reused-name and `thread human` tests (7 checks).
- For PHASE-09: `not-served-yet` lists only `tail`; `read-under-lock` (`broker/broker.lisp`) takes `with-turn` and a read-only
  transaction, so `tail`'s subscribe (a memory write under the lock) fits it; `view-row`'s 17-key object (`thread-object`,
  `core/views.lisp`) is not exported.

### PHASE-09 result

- Gate green, 28 s of 30 (test-broker 22 s, test-program 20 s, test-human 16 s). Checks: core 11564, human 1347, broker 1354,
  mail 751, wakes 969, program 84; client, e2e pass.
- Workers: pi `implement` x6 (T1 core skeleton + VT-1 tests; T2 core code; T3 VT-2 broker tests, which hit its request
  ceiling and then its context cap on the continuation; T4 store, socket server, broker; T5 review fixes), about $0.45.
  Opus `capsule-worker` reviewed the diff (reason: live event stream, fan-out under the state lock, bounded outboxes, slow and
  dead readers, a savepoint in the transaction; the charter marked it earned): no blocker; 2 major, 8 minor.
- Misses: pi's T1 compared JSON arrays with `equal` (always false): I compare them by content. pi's T2 used `ecase` on
  strings (worked only by literal coalescing): `cond`/`string=`. pi's T3 left two test defects (a `$2` parameter passed two
  values; 65536-character bodies plus a prefix over the text limit) and a context-failure test whose notifying send ran with
  no subscriber: I fixed both and made one send carry the failure.
- Review findings settled (T5 fixed all but two): history `wake` "null" for quiet mail (jzon's `null`) → fixed, asserted; the
  context-failure test did not need the savepoint → the injected failure is now a database error (`select 1/0`); an error
  escaping `publish` skipped effects → effects set first, one `serious-condition` handler; a failed `tail` stayed
  subscribed → removed; cut-off left the wake byte → read; `cut-off` takes the owner; every human close took the state lock
  → only a subscribed one; counts never reset was untested → test added; log match `"dropped 1 subscriber"`; the 0.8 s
  timing → 4 s; duplicated `field-key`/`json-keyword`, subscriber removal, plist helpers → merged. Accepted: the bound
  counts the queued outbox, not a taken batch (C-91 realisation variance); history ties within one `now()` order by source,
  then ID, not fact order (§5 asks only a stable order).
- Negative controls: `event-context-or-failure` without `with-savepoint` fails the context-failure test (the send does not
  commit); publication without `:bounded t` fails the never-reading subscriber test.
- For PHASE-10..12: every event has a fixed key set per name (absent values `null`): an `ack` of a letter has `retired` and
  `retired_project` null; a `wake` from `:wakes-changed` has `hint` null; a history `wake` has `count`, `deliveries` and
  `truncated` all null. The CLI's `deliveries=?` rule should key on `count` null. History events inside the answer are full
  event objects (`"type":"event"` first), as `result-of-tail.json` shows. The overflow and failure log lines start `tail:`.

### PHASE-10 result

- Gate green, 26 s of 30 (test-broker 21 s, test-program 18 s, test-human 14 s, test-client 10 s). Checks: core 11564,
  human 1346-1348 (varies run to run with no Lisp change; PHASE-09 had 1347), broker 1354, mail 751, wakes 969, program 84;
  client 53 connection tests (46 old unchanged, 7 new), test-client 573; e2e pass.
- Workers: pi `implement` x2 (T1 VT-1 contract tests; T2 code), about $0.13; no Claude spawn (small diff, no trust boundary).
- Misses: pi's T2 made the not-foreground control pass by a `beforeExit` listener in `WaitingRequests` calling
  `process.exit` (it would have run inside every harness): removed; the control script no longer top-level-awaits a
  promise that never settles (Node exits 13 for that). pi moved `takeAnswer` out of `openConnection` with five parameters to
  meet `max-lines-per-function`: restored; the line budget is met by `hold` moving to `WaitingRequests`' constructor and a
  flat event branch.
- Negative controls: request timers unref'd in the foreground fails the three foreground tests; `lose` a no-op fails the
  retransmit test; `onEvent` not called fails the onEvent and pause tests; `pause` a no-op fails the pause test.
- For PHASE-11/12: `connectClient({ socketPath, hello, onEvent?, foreground: true }, times)` gives `Client { request, close }`;
  `request(type, fields, limit?, { retransmit: false })` for a cap write. `WaitingRequests({ hold })`; `lose()` fails written
  no-retransmit entries with `no-answer` (from `onEnd` and `sendAll`). `openConnection`'s `events.onEvent` takes events
  (without it, an event is answered `unknown-type` as before); `Connection.pause()`/`resume()`. A foreground client holds the
  process only while a request waits: `tail` (openConnection directly) must hold its own process (§8).

### PHASE-11 result

- Gate green, 27 s of 30 (test-broker 22 s, test-program 19 s, test-human 15 s, test-client 11 s). Checks: human 1348,
  broker 1354, mail pass, wakes 969, program 84; TypeScript 611 tests (cli 38 new); e2e pass.
- Workers: pi `implement` x6 (T1 format tests; T3 command tests A + `cli/testing.ts`; T2 `cli/format.ts`; T4 command tests B;
  T5 spawned tests + `runNode` `limit`; T6 code; T7 refactor), pi `judgement` x1 (side task), about $0.30; no Claude spawn
  (TypeScript only, no trust boundary beyond the refusal, which a spawned test covers).
- Misses: pi's T6 looked commands up in a plain object (`postal constructor` reached `Object`'s members): T7 uses a `Map`,
  with a test. T6 left dead `type`/`fields`/`retransmit` in the request spec and repeated the `--json`/`more` branch in every
  printer: T7 centralised them (`jsonKey`). Test files lacked `void test(...)` (lint): fixed. My T3 brief's bad-tag case had
  no positionals (masked by arity): fixed the test. `npx biome` resolves an unrelated npm package; use the `biome` on PATH.
- Negative controls: a cap write sent with retransmission fails EX-4 (the resend reaches the second connection);
  `foreground: false` fails the four spawned liveness tests; a refusal that ignores a blank `POSTAL_SOCKET` fails the blank
  and before-parsing tests.
- Side task (`:human` count 1346-1348): `tail-history-and-live-partition-concurrent-sends-without-loss-or-duplicates`
  asserts once per live event and how many of 16 concurrent sends land in history is a race: a loop counting checks.
  Found too: `history-and-live-ack-of-a-notice-…` skips six checks if the live message event is missed (`when live-message`,
  no prior assertion): ISS-006.
- For PHASE-12: `cli/commands.ts` has a `Map` command table (`usage`, `options`, `socket`, `request`, `print`, `jsonKey`);
  `tail` is not in it. `cli/format.ts` has `party`, `field`, `oneLine`, `preview`, `time`, `shortId`, `launchName` and the
  record builders; tail's per-kind table goes there. `cli/testing.ts`: `startRuntime`, `runPostal(argv, runtime, times?,
  now?)`, `serveOne`, `acceptHello`. `runNode`/`runScript` take a watchdog `limit`. `runtimeDirectory` lives in
  `client/runtime-directory.ts`.

### ISS-007 fix

- Gate green, 27 s of 30 (test-broker 21 s, test-program 18 s, test-human 14 s, test-client 10 s). Checks: core 11577, human 1384,
  broker 1354, mail 751, wakes 969, program 84; client 613 tests; e2e 147.
- Fix (additive, every caller): `status` deliveries gain `to_project` and `to_retired` (`status-delivery` struct, `read-status-deliveries`,
  which replaces the now-unused `read-deliveries-of-message`); inbox letters gain `from_retired` (`letter-sender-retired-p`). `cli/format.ts`
  `recordStatusDelivery`/`recordInbox` pass the flags to `party`, so a live party prints by name. Examples updated
  (`result-of-inbox.json` also gained the `from_project`/`recipient_project` it lacked).
- Workers: pi `implement` x2 (T1 tests; T2 code), about $0.22; no Claude spawn. pi's T1 wrote `(is present-p ...)` (not a FiveAM form);
  T2 fixed it. The gate caught one expectation outside both briefs: `tests/mcp.test.ts`'s exact status object (updated, both new keys asserted).
- Negative control: `status-answer` without `to_project` fails `a-human-status-and-inbox-mark-a-retired-party` (6 checks).
- C-143's realisation variance (full IDs in inbox/status) removed from the ledger: the flags now exist and the CLI uses them.

### PHASE-12 result

- Gate green, 26 s of 30, 27 s after the refactor (test-broker 22 s, test-client 11 s). Checks: core 11577, human 1384,
  broker 1354, mail 751, wakes 969, program 84; client 640 tests (tail 8, format 19 new); e2e pass.
- Workers: pi `implement` x5 (T1 `recordEvent`/`eventMatches` unit tests; T2 in-process tail tests + `FakeTailOutput`; T3 spawned
  fixture `spawnNode`/`FakeConnection.publish` + 2 spawned tests, parallel with T4 code; T5 refactor: one party table for lines and
  filters, one mail-line prefix, one kind `Map`), about $0.32; no Claude spawn (TypeScript,
  no trust boundary). Spec: `.doctrine/state/slice/007/p12-spec.md`.
- Misses: T4 made `cli/tail.ts` and `cli/commands.ts` import each other: `runTail` now takes the hello builder and `MORE_TEXT`
  lives in `cli/format.ts`. A failing in-process tail test left `tail` running and hung the test file: `tailOutput(t)` stops it
  after each test. pi's `publish` closed at the unread bound by speed alone, and a pipe stdout is blocking on Linux, so the
  spawned memory test passed with the pause removed: `publish` now waits `patience` (500 ms) for a drain before closing, and
  the spawned wrapper makes stdout non-blocking (C-104 realisation variance).
- Follow-up commit: `doctrine slice verify-vt` found no `--project` in `cli/tail.test.ts` (the filter tests were in `format.test.ts`):
  added an in-process `--project alpha` test over two projects' mail to human and the human's acks, history and live (pi
  `implement`, $0.02); an ignored `--project` fails it. VT-1 passes.
- Negative controls: no `pause` fails the in-process block test and the spawned bound test (`exhausted`); history on every
  connection fails 3 tests (both resubscription tests, the restart test); a gap for a failed connect fails the no-gap test.
- Choices (spec): exit 0 on SIGINT/SIGTERM and EPIPE, 1 on an error answer; a gap only for a connection whose hello was
  accepted; the answer limit (`times.answer`) also bounds the hello and the `tail` answer; every mail line shows `m:` then `d:`
  (the design's `ack` example shows `d:` only); a notice's and a notice-ack's from-party is the retired launch, by name.
- For PHASE-13: `postal tail` uses `runtime/human.sock`; `main`'s 6th parameter is `TailIo`. With a blocking pipe, a SIGINT
  waits until the reader drains or closes (C-104 variance); watch at PHASE-14. `doctrine slice verify-vt 7` still flags
  earlier phases' VT keywords (PHASE-05 VT-1/VT-3, PHASE-11 VT-1/2/4): pre-existing, not PHASE-12's.

### PHASE-13 result

- Gate green, 26 s of 30 (test-broker 21 s, test-program 19 s, test-human 15 s, test-e2e 11 s, test-client 10 s). Checks: core 11577,
  human 1384, broker 1354, mail 751, wakes 969, program 84; client, e2e pass (`tests/human.test.ts` 5 tests, about 1-2 s each).
  `nix build .#postal-launcher` passes its install check (`postal-launch` and `postal` both exit 2). `doctrine slice verify-vt 7`:
  PHASE-13 VT-1 passes (delta recorded for c1cf3a1).
- Commit c1cf3a1. `flake.nix` changed (package outputs only; `dev-tools` unchanged, so the quotient forms' tools are unchanged).
- Workers: pi `implement` x4 (T2 `shell/_postal`; T4 documents; T3 fixtures + exchange and one-line tests; T5 spawn refactor,
  queues wake, cap, reuse, cap-lost tests), about $0.25; no Claude spawn (test code and documents, no trust-boundary code
  changed). Packaging (`flake.nix`, `justfile`) was mine: smaller than a brief.
- Found: the launcher package's install check failed at HEAD since PHASE-11 (`lib/postal/postal-launch.ts` imported
  `../client/runtime-directory.ts`, not installed). `lib/postal` now mirrors `launcher/`, `cli/`, `client/`. `zsh -n a b` checks
  only `a`, so `lint-sh` runs one `zsh -n` per file (a syntax error in `_postal` fails it; the two-argument form did not).
- Misses: pi's documents invented a jail check (`/run/postal` holding only `postal.sock`): rewritten from design §3 (a jail mounts
  only `<runtime>/launches/<id>/`). A duplicated line in install.md removed. pi's tests duplicated the CLI environment and
  `retires`: now `TestHost.postalChild` and a shared `retires`.
- Negative controls: the CLI's cap sent with `retransmit: true` fails the lost-cap test (exit 0, not 1: the resend went through);
  a `flake.nix` without `client/lines.ts` fails the install check; a syntax error in `shell/_postal` fails `lint-sh`.
- Not done: the database-unchanged check has no injected-write control (a control snapshot pair with nothing between proves the
  window quiet). `postal list` from the built package reached the host's service broker once (read-only) during the smoke run.
- For PHASE-14: zsh `fpath` for `share/zsh/site-functions` is unchecked (install.md §2 says how to check). ASM-001, ISS-004 and
  tail's SIGINT on a stalled pipe (C-104 variance) stay open.

### Cleanup before audit

- Gate green, 27 s of 30. Checks: core 11577, human 1385, broker 1354, mail 751, wakes 969, program 84; client and e2e pass.
  `doctrine slice verify-vt 7`: no FAIL (the four UNATTRIBUTABLE of PHASE-06/07 are unchanged and not in this charter).
- VT keywords fixed (the behaviour was tested under other names): PHASE-05 VT-1 `listeners` -> `listener-owners`; PHASE-05 VT-3
  `read-name-holders` -> the test's name `two-live-holders` and its control note `read-name-holder (limit 1)`; PHASE-11 VT-1 the
  keyword now matches the source text `critical\\sreviewer\\sA` (the TS literal escapes its backslash); PHASE-11 VT-2 `test_file`
  -> `cli/commands-more.test.ts` (the thread/queues/cap tests, with `no-answer` and the not-resent cap test), `retransmit` ->
  `is not resent`; PHASE-11 VT-4 `spawn` -> `runNode`, the two command keywords -> the late-broker test names.
- Test added: PHASE-11 VT-4 had no late-broker case for `postal send` (EX-6 names both). pi `implement` added
  `send waits for a broker that starts late` in `cli/postal.test.ts` (about $0.01). Negative control: its broker in another runtime
  directory fails it ("waited too long: a connection").
- ISS-006 fixed: `history-and-live-ack-of-a-notice-...` asserts the live message arrived before its `when`. Wait is already bounded
  (`tail-collect-until`, 2 s a line, stops on the ack, which follows the message in stream order). Negative control: the live
  message predicate matching nothing fails the new check (1 check) where it used to skip 6. `:human` green three runs, 1385 checks.

## Autonomy log

- PHASE-01: `read-standing` takes the address text `"human"` (→ `:live`); `read-delivery-prefixes` answers one ID list per prefix, in order;
  prefixes compare by `left(id::text, length(p))`, not `LIKE`. Why: §4 leaves the signatures open; keeps scope. Tier: decided.
- PHASE-02: example owner/role metadata is the directory (`human/`, `admin/` below a kind or code; top level = launch, adapter). Why: RV-040
  F-3 asked for metadata and left the form open; paths keep payloads byte-identical across roles. Tier: decided.
- PHASE-02: split into four pi runs (Lisp tests, Lisp code, examples + VT-4, TypeScript). Why: phase size. Tier: decided.
- PHASE-03: the core takes `candidate` structs (id, time, direction, other party) for `ambiguous-id`; PHASE-01's prefix reads return IDs
  only, so building candidates (and any widening of those reads) is PHASE-05's shell work. Why: §3 asks the message for time and
  party; §4 leaves the read shapes open; keeps scope. Tier: decided.
- PHASE-03: resolution is one step (`resolve-request`) after replay and before the existing rules, for the human caller only; the
  record keeps the request as typed. Why: §4 "replay comes before resolution"; one rule path. Tier: decided.
- PHASE-04: `:notify` effects come after every other effect (the answer, or `:close-socket` `:delete-files`); the human's own requests
  give none. Why: §4/§6 leave the order open; the sender is answered first. Tier: decided.
- PHASE-15: test helpers' `::` references to renamed socket-server internals (`find-listener`, `listener-connections`,
  `listener-socket`; `broker/t/socket-server-test.lisp`, `check-test.lisp`, `requests-test.lisp`) changed with the teardowns. Why:
  VA-1 forbids assertion changes; these are symbol names in helpers, no assertion. Tier: decided.
- PHASE-15: an owner's key text is `launch-id-text`, or `"human"`/`"admin"` (`owner-text`); `listener-owners` is the new export the
  teardowns and `stop-broker` loop over; the `launch-socket` struct became `listener` (`owner`, `socket`). Why: §3 names the table
  and the key text, not the rest. Tier: decided.
- PHASE-05: the prefix reads return `candidate` structs (time, direction, party) instead of IDs; `human-store-test` compares
  `candidate-id`s. `agents-where` takes a parameter list and runs through `cl-postgres` (Postmodern's `query` cannot take a list).
  Why: carry-forward from PHASE-03; one read per prefix. Tier: decided.
- PHASE-05: T3 moved from pi to a Sonnet capsule-worker. Why: the pi gateway answered 402 (no balance). Tier: decided (worker
  upgrade).
- PHASE-05: `with-held-call` gained `:when` and `steps-of-check` skips human/admin opens (`broker/t/test-threads.lisp`,
  `requests-test.lisp`, `check-test.lisp`). Why: every check now opens human.sock and admin.sock first (EX-1); the assertions are
  unchanged. Tier: decided.
- PHASE-05: `change-as-human` passes memory-key NIL; `commit-change` is not widened. Why: the human's effects need no owner
  (`:answer`, `:notify`). Tier: decided.
- PHASE-05: RSK-005 and IMP-005 opened from the Opus review (pre-existing / out of scope). Tier: deferred.
- PHASE-06: `cap` resolves the name and decides in ONE `commit-change` (memory-key NIL; `launch-state` factored out of
  `change-launch`), not resolve-under-lock then `change-launch`. Why: no gap between resolution and decision, same lock and change
  path, refusals answered by the core (`cap-target`). Realisation variance on C-61 / EX-1 ("via change-launch"); flag for audit.
  Tier: decided.
- PHASE-06: `name-refusal` (`core/mail.lisp`) holds the `no-such-name`/`ambiguous-name` texts for send and cap. Why: DRY. Tier: decided.
- PHASE-07: the `:notify` effect carries the delivery ID, `(:notify TITLE BODY DELIVERY)`, so a failure line names `d:<8>` with
  no title or body (RSK-003); four PHASE-04 expectations in `decide-test` changed to the four-element form. Why: §6 asks for the
  delivery's short ID in the log and the effect had none. Tier: decided (design detail; flag for audit).
- PHASE-07: `make-notifier` takes `:queue-limit :run-limit :join-limit` keywords; the defaults are the bounds (100, 5 s, 2 s; poll
  50 ms) and a test asserts them. Why: tests of kill, drop and join run in under a second each. Tier: decided.
- PHASE-07: the notifier kills the child's process group (run-program makes the child a group leader), not only its PID. Why:
  Opus review probe: a wrapper's grandchild outlived the kill. Stronger than §6 ("kills it"). Tier: decided.
- PHASE-07: whitespace-only `POSTAL_NOTIFY` counts as blank, and the value is trimmed. Why: §6 is silent; matches `setting`. Tier:
  decided.
- PHASE-07: recorder helpers moved to `broker/t/recorder.lisp` (shared by notifier and process tests). Tier: decided.
- PHASE-08: `queues` with a name and its `strandings` show at most 500 objects each (read 501 for `more`), then the 960 KiB fit;
  the oldest 500 are kept (a queue shows what waits longest). `strandings` and `stranded N` stay global with a name. Thread
  `address` echoes the request as typed (the example's form); a notice's `bytes`/`text` are null. Why: §8 bounds the line,
  not the read, and is silent on the rest. Tier: decided (realisation variance C-152 recorded).
- PHASE-08: one shared `name-holder` (`core/mail.lisp`) for `cap-target` and `view-address`; `no-such-launch-message` shared
  with send. Why: DRY. Tier: decided.
- PHASE-08: the views' answers are shaped after the lock is released (reads only under `read-under-lock`). Why: DEC-011,
  the lock stays short. Tier: decided.
- PHASE-08: protocol examples' `bytes` corrected to 32 and `follows`/`reply_to` added to `event-message.json` (PHASE-02
  carry-over). Tier: decided.
- PHASE-09: every event carries its name's full key set, `null` where §5's table lists a field only for some facts (`ack`
  `retired`/`retired_project` for a letter, `wake` `hint` for `:wakes-changed`); a history `wake` has `truncated` null with
  `count` and `deliveries`. Why: §5 lists fields per row, and a fixed shape keeps the CLI's filters simple; none is made up
  (F-8). Tier: decided (flag for audit).
- PHASE-09: the publisher encodes each event once per `full` value and posts octets; `post` accepts an octets line;
  `make-socket-server` takes `:outbox-events`/`:outbox-bytes` (defaults 1000 / 8 MiB, asserted). `cut-off` (new) ends a
  subscriber for the publisher. Why: one encoding for N subscribers; small bounds keep the tests fast. Tier: decided.
- PHASE-09: the outbox bound counts what is queued, not a taken batch being written (C-91 realisation variance). Tier: decided.
- PHASE-09: `read-event-context` is one statement (tagged rows); `read-history` one statement (JSONB rows); history ties
  order by time, source, then ID. Tier: decided.
- PHASE-09: gate 28 s, under 30 s; no test dropped. Tier: decided (recorded).
- PHASE-10: `foreground` holds the process by referencing each waiting request's time-limit timer
  (`WaitingRequests({ hold })`), not the socket and reconnect timer; same liveness (VT-1). Realisation variance C-134
  recorded; flag for audit. Tier: decided.
- PHASE-10: `onEvent` takes the existing `EventMessage` type (design: `BrokerEvent`); variance C-131. Without `onEvent`, an
  event is still answered `unknown-type` (existing test, VA-1). Tier: decided.
- PHASE-10: `WaitingRequests.lose()` holds the no-retransmit rule, called from the connection's `onEnd` (at once) and from
  `sendAll` (§8). Tier: decided.
- PHASE-10: gate 26 s, under 30 s; no test dropped. Tier: decided (recorded).
- PHASE-11: details §8 leaves open fixed in `.doctrine/state/slice/007/p11-spec.md`: `oneLine` cuts to the limit then appends
  `…` (201 code points shown at most); ages as `d h m s` with leading zero units dropped; `--json` prints `agents[]`,
  `deliveries[]`, `entries[]` one per line and every other answer's value as one line; `--names` asks `all: true` and prints
  each live name once; usage errors connect to nothing. Tier: decided.
- PHASE-11: inbox sender and status recipient print by full launch ID (no retired flag in those objects); inbox's `re` slot
  is `-` when absent; queues-with-name puts `wake=` before the preview; unreachable texts name CLI commands. Realisation
  variances C-143, C-144, C-148, C-130 recorded; flag for audit. Tier: decided.
- PHASE-11: status objects lack `to_project` (C-77 says every delivery object carries both projects) and the human's inbox
  and status lack retired flags: the CLI prints `-` / full IDs; broker fix → ISS-007. Tier: deferred.
- PHASE-11: `runtimeDirectory` (+ `nonEmpty`, `withoutLastSlash`) moved to `client/runtime-directory.ts`; the launcher
  imports it. Why: §3 "by the same rule", no copy. Tier: decided.
- PHASE-11: side task: `:human` check-count variance is a loop counting checks (decided); a timing-skippable assertion in
  `tail-test.lisp` → ISS-006, not fixed here (PHASE-09's test). Tier: decided / deferred.
- PHASE-11: gate 27 s, under 30 s; no test dropped. Tier: decided (recorded).
- Seat, after PHASE-11: ISS-007 (C-77 unmet: `status` deliveries lack `to_project`; no retired flags for the CLI's party names) is a gap in this
  slice's own explicit commitment, additive and in scope. Fix it as the first commit of the PHASE-12 charter (broker + examples + CLI), with a test
  that would have caught it; then close ISS-007. Tier: decided.
- ISS-007 fix: the flags are added for every caller (launches' inbox and status too), not only the human's: one `entry-object` and one
  `status-answer` path; additive under protocol version 1 (DEC-007). Why: one code path; C-143 says "the broker's objects carry". Tier: decided.
- ISS-007 fix: C-143's realisation variance removed from `commitment-ledger.toml` (no longer true); ISS-007 resolved (fixed). Flag for
  audit. Tier: decided.
- ISS-007 fix: gate 27 s, under 30 s; no test dropped. Tier: decided (recorded).
- PHASE-12: details §5/§8 leave open fixed in `.doctrine/state/slice/007/p12-spec.md` (exit codes, gap only after an accepted
  hello, filter parties per kind, the per-kind line table, `TailIo` and `main`'s 6th parameter). Tier: decided (flag for audit).
- PHASE-12: mail lines print `m:` then `d:` for `ack` too (design example shows only `d:`), per §8 "IDs" (every line that lists a
  delivery shows both). Tier: decided (flag for audit).
- PHASE-12: C-104 realisation variance: Linux pipe stdout is blocking, so the spawned test makes its stdout non-blocking to keep
  EX-3's negative control discriminating; `publish` waits 500 ms for a drain before it closes at the bound. Tier: decided (flag
  for audit).
- PHASE-12: gate 27 s, under 30 s; no test dropped. Tier: decided (recorded).
- PHASE-13: `lib/postal` mirrors the repository's directories (`launcher/`, `cli/`, `client/`) so relative imports hold; the
  launcher's TypeScript moved from `lib/postal/postal-launch.ts` to `lib/postal/launcher/` (nothing in `~/flakes` names it). Why:
  the launcher's install check failed since PHASE-11. Tier: decided (flag for audit).
- PHASE-13: the install check runs `postal` with `POSTAL_RUNTIME_DIR=$TMPDIR`, since `postal` reads its runtime directory before
  its arguments and the build has none. Why: keeps PHASE-11's order; the check still proves every import loads. Tier: decided.
- PHASE-13: `tests/relay.ts` gained a socket path argument, `requestLines` and `dropAfter` (drop the answer after a `cap` line and
  break that connection); `TestHost` gained `postal`, `postalChild`, `recorder`, `snapshot`; `retires` moved to `tests/testing.ts`.
  Tier: decided (fixtures).
- PHASE-13: gate 26 s, under 30 s; no test dropped. Tier: decided (recorded).
- Cleanup: five verify-vt failures. Four were keyword or test_file drift (PHASE-05 VT-1, VT-3; PHASE-11 VT-1, VT-2): keywords and
  test_file now name what the tests hold; no `expects` changed. PHASE-11 VT-2's `expects` spans `commands.test.ts` (list..status)
  and `commands-more.test.ts` (thread, queues, cap); the VT names the second. Flag for audit. Tier: decided.
- Cleanup: PHASE-11 VT-4 lacked `postal send` against a late broker: test added (pi), with a negative control. Flag for audit.
  Tier: decided.
- Cleanup: ISS-006's one-line assertion written by me, not pi (a brief would cost more than the edit). Tier: decided.
- Cleanup: gate 27 s, under 30 s; no test dropped. Tier: decided (recorded).
