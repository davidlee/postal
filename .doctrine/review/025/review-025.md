# Review RV-025 — reconciliation of SL-003

Adversarial-review ledger. Structured findings live in the sister
ledger toml; this prose companion carries the reviewer's framing.

## Brief

Mode: conformance. Surface: the primary tree on `main` at 5e25239. Raiser and responder are one agent, which did not drive the implementation.

Lines of attack:

- Only `gone`, about the stored process, may retire a launch. Only three known names may be deleted, the registration last.
- Nothing is stored, remembered or done when a change fails before its commit. Nothing is claimed when the store is lost.
- Only the latest run speaks for a launch. A client never holds its harness up.
- Where code and design differ in wording, or the design is silent, the difference is written down.
- `docs/brief-v0.1.md` agrees with the accepted decisions (the user left four places to this audit).

Evidence gathered by this audit, and not taken from the notes:

- `just gate` at 5e25239: exit 0, 17 s. Core 1291 checks, broker 1002 + 63. `doctrine slice verify-vt 3`: all pass.
- `doctrine slice conformance 3`: see the finding on it.
- All of `broker/*.lisp`, `broker/core/`, `client/*.ts` without tests, `tests/launcher.ts` and `tests/end-to-end.test.ts` read by hand against the design.
- 13 mutations of its own in copies of the tree, with an unchanged copy that passed all suites. All 13 made a suite fail:

| Mutation | Suite that failed |
|---|---|
| Boot compared before the PID namespace; unknown retires; the file's process checked instead of the stored one; an old run's adapter preferred | core |
| EPERM counted as no process; registration deleted first; `internal` after a lost store; `hello` does not read the file; memory set before the commit | broker |
| Connections not woken when a launch closes | broker: failures, then the run hung and hit the 280 s limit of the trial |
| A stop deletes the launch's files | program |
| No resend after a reconnect | client |
| The launcher matches the session's name only | e2e |

Not looked at: the test files other than the end-to-end ones, and the remaining controls in the notes, which stay the sub-orchestrators' reports.

## Synthesis

**The code does what the locked design asks.** The audit tried the rules that cannot be undone or that another step builds on: what retires a
launch, what is deleted, what happens when a change fails, and which run speaks for a launch. It found no defect in them. All 13 mutations of these
rules made a suite fail. No finding is a blocker or major, and none needs a change to the code.

**What the findings have in common:** the implementation and its reviews settled things after the design was locked, and the design did not
follow. Seven of the eleven are of that kind (F-1 to F-6, F-8). They matter because IMP-001 (real launchers) and step 4 (mailbox, CLI and agent tools) will
read the design, not the notes. The reconciliation brief below has the exact changes.

**Done in this audit:**

- The v0.1 brief now follows DEC-005, DEC-008, DEC-010 and the design in the four places that contradicted them (F-7). The user left the choice to the
  audit.
- Two pieces of later work have backlog items (F-10): CHR-007, the broker as a user service, and CHR-008, pi's conversation ID on a tool call.

**Accepted, with the reason:**

- Another writer on the broker's standard error can block its log, and with it every change (F-9). It needs a shared pipe whose reader has
  stopped, and a write in one short moment. Nothing starts the broker that way yet. CHR-007 must settle it before something does.
- The smaller risks and slips of the run (F-11). None left anything to repair.

**Risks that remain after this slice:**

- No real launcher, harness or jail has used this code. The stub launcher's reading of `zmx list` was never tried on the real output. IMP-001 has
  to do that first.
- A database that hangs without disconnecting stops every change, the check and the stop, without a limit. Only a service manager ends that
  (CHR-007).
- The client drops a connection when the broker leaves its data unread for 300 ms. That suits today's short messages. Step 4's design must look at
  it again.

**Limits of this audit.** One agent raised and answered the findings. It did not write the code. The test files other than the end-to-end ones were not
read, and the controls in the notes were not repeated.

## Reconciliation Brief

All entries are for this slice's own files. No ADR, policy, standard or spec changes, so no revision (REV) is needed. `plan.toml` does not change.
The code is the reference for every entry.

### Per-slice (direct edit)

Section 2 of `.doctrine/slice/003/design.md`:

- **Process table, fourth row (F-2):** `/proc/PID/stat` also counts as unreadable when `/proc` belongs to another PID namespace than the broker's own.
  Its pids then mean other processes. The broker sees this in the line `NSpid` of `/proc/self/status`, which has exactly one number when the two
  are the same.
- **"What a launcher must do" (F-2):** before the launcher reads a process from `/proc`, for its ancestors in step 2 as well as for step 4, it
  checks the same line, and has no messaging if it does not have exactly one number.
- **The same list, step 4 (F-5):** `git` gets at most 5 s, like `zmx list`. If it fails, or the repository has no worktree, there is no messaging; only
  "outside a repository" falls back to the start directory. The registration file has mode 0600, also shown in "Files".
- **"Retires" (F-5):** the broker finds a retired launch again only by its registration file. If that is missing and the directory is not empty,
  the directory stays until the next reboot.

Section 3:

- **Error table, last row (F-1):** `internal` is the answer only while the store still works. If it is lost, the connection ends without an answer,
  because nobody knows whether the transaction was committed. The same happens to a request that arrives while the broker stops. The client
  sends the request again.
- **`wake` (F-5):** refer to DEC-007 for the limit of 30 s on a wake's result.

Section 4:

- **Diagram and module table (F-3):** add these modules, and move the start from `broker` to `main`:

  | Module | Owns |
  |---|---|
  | `core/json` | Octets → one JSON object |
  | `core/fields` | Field rules and character classes that the other core modules share |
  | `condition-text` | The text of a condition, for a log line or a reason. Used by `socket-server`, `runtime-files`, `broker` and `main`. |
  | `main` | Settings, start, log, signals and exit. Its thread does the checks. Uses `broker`, `store`, `runtime-files`, `condition-text` and the core. |

- **"Whether the socket is open is asked, not remembered" (F-4):** only the check opens these sockets. The check closes them, and so does the
  stop, after the checks have ended. There is one exception: an accept thread that fails closes its own launch's socket. A check that had just
  seen the socket open then does nothing, and the next one opens it again.
- **Check table, last row (F-5):** say that it includes a good file whose process is unknown: nothing is stored until the process is
  seen.
- **"Facts" (F-6):** the log can lose lines. One that cannot be written at once is dropped, so that no change waits for the log's reader. So neither
  the evidence of a retirement nor an overwritten value is certain to be in it. No decision depends on it.
- **"Failures" (F-5):** a database that hangs without disconnecting has no limit: changes, the check and the stop wait for it. A detach that fails
  is done again by the next check.

Section 5:

- **"Requests while disconnected" (F-5):** without a socket path or a run, a report fails at once, not after 10 s.
- **"Connecting" (F-5):** data that the broker does not take within 300 ms ends the connection, because it would keep the harness's process alive. Step
  4's longer messages need another look at this limit.

Section 6, code impact:

- **Paths (F-3):** `broker/core/` and `broker/*.lisp`, not `broker/src/`.
- **Tools (F-8):** `flake.nix` adds `jzon` and `git`. `package.json` leaves the table, and `biome.json` joins it.

Selectors of SL-003, which `doctrine slice conformance` reads:

- **F-8:** `doctrine slice selector rm 3 package.json`. The change to section 6 only mirrors it. `flake.nix` keeps its selector and stays
  "undelivered": commit 454e904 delivered it outside the recorded phases.

## Reconciliation Outcome

The user agreed to these edits on 2026-12-17. Every entry of the brief is done. No REV was needed.

### Direct edits applied

All in `.doctrine/slice/003/design.md`, unless another place is named.

- Section 2: whose `/proc` it is, in the process table and in the launcher's step 2 (F-2). The limit and the failures of git, mode 0600, and a retired launch
  without a registration file (F-5).
- Section 3: `internal` only while the store works, and the two cases without an answer (F-1). The wake's 30 s, from DEC-007 (F-5).
- Section 4: the diagram and the module table (F-3). Who closes a launch's socket (F-4). A good file with an unknown process, a database that hangs, and
  a detach that fails (F-5). The log can lose lines (F-6).
- Section 5: the 300 ms limit, which is fixed and not a parameter, and the report that fails at once (F-5).
- Section 6: paths (F-3) and tools (F-8).
- Selectors: `package.json` removed with `doctrine slice selector rm` (F-8). Conformance now reports only `flake.nix` as undelivered, as the brief expects.

### Done in the audit

- F-7: `docs/brief-v0.1.md`. F-10: CHR-007 and CHR-008.

### Tolerated

- F-9 and F-11, with the rationale in their responses. CHR-007 carries what is left of F-9.

### The design run

It stays locked. `doctrine design adopt` refuses at this stage and says to edit `design.md` directly. The run shows `RV-007 STALE`, which means that the
design has changed since that review. It did so before this reconciliation too.
