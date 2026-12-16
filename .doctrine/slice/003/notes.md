# Notes SL-003: Launches and attachments

Durable per-slice scratchpad — tracked in git. The place to lift anything from a
disposable phase sheet (`.doctrine/state/.../phase-NN.md`) that must survive
`rm -rf` before the slice close-out audit harvests it.

## 2026-12-16: scoped

**User's rulings:**
- A normal slice: research, design, plan and phases. This differs from SL-001 and SL-002, which had no formal plan.
- Registration by the real launchers is separate work (IMP-001), after this slice and before step 4.
- A request with no conversation ID: not settled. The user leans towards failing loudly, and will rule on it in the design. The scope has
  the evidence and a proposal.

**Adapter choice:** the SL-002 evidence answers it (scope, "Choosing between live adapters"). The user has not objected to keeping the rule
inside the broker.

## 2026-12-16: research round

`research/research.md` (local, gitignored). What the design must deal with:

- **Late registration:** the jail launcher replaces itself with `bwrap`, so a record of the launch must outlive it. It can create and mount
  the launch's directory while the broker is down, and the broker opens the socket in it later (EVD-012).
- **Retirement:** poll `zmx list` (4 ms). zmx has no events. A failed call retires nothing.
- **A session can hold a shell** that runs several harnesses in turn. The brief's definition of a launch does not cover that. The user rules.
- **Listen backlog:** 16 refused half of 50 simultaneous clients with `EAGAIN`; 128 served them all.

## 2026-12-16: design run, first answers

- The user confirmed the binding rules, the ten questions and the overall shape, and chose one launch per zmx session instance (DEC-005).
- At revision 13 the run recorded `design-accepted` by an agent's mistake. The user has accepted no design. The user says that it goes stale
  by itself (2026-12-16).
- **A hung session is not a gone one** (zmx 1.0.2, scratch `ZMX_DIR`, session process stopped with SIGSTOP). `zmx list` waits 1 s, exits 0 and
  shows `name=b.1 err=Timeout status=unreachable`, with no pid or created. An ended session is absent. So a launch has gone only if a
  successful list lacks its name, or shows the name with another pid or created.
- **The wrong zmx directory looks like "everything has gone"**: an empty one gives "no sessions found" and exit 0. The broker must list the
  same directory that the launch was started in.

## 2026-12-16: can an agent misuse the registration files? (inq-11, raised by the user)

Tested with a scratch directory laid out as in DEC-006:

| Who | Registration files | Own launch directory |
|---|---|---|
| Jailed (plain `bwrap` with the directory mounted read-only) | Not visible | Cannot delete, move, replace or chmod the socket, or add a link |
| Unjailed Codex in its `workspace-write` sandbox | Can read, cannot write | The same. **It can write to `/tmp`.** |
| Any other unjailed process | Can write: it runs as the same user. Brief §3 already accepts this. | The same |

`jail-scan.nix` already names the whole runtime directory among the paths that it checks for (lines 135 to 137; read, not run).

## 2026-12-16: all design questions answered

DEC-005 to DEC-011. Tests (inq-10): shared protocol examples, mostly unit tests and few end-to-end tests. JSON Schema stays in reserve (user).
The gate takes 3 s today, run as `nix develop -c just gate`. Outside the dev shell it fails, because `biome` is missing.

## 2026-12-16: status and next steps

The user accepted all six sections and the design on 2026-12-16, and closed RV-007 as conducted. The design run is `locked` (revision 56).

The plan has twelve phases (`plan.toml`, reasons in `plan.md`). Phase 12 runs between 7 and 8.

**Next:** `/super-orchestrator`, as sketched in `orchestration.md`. Plan and sketch accepted by the user on 2026-12-16. The pi sandbox for this project
still needs `quotient allow` from the user, and then a probe.

`STALE` beside RV-007 in the run's status only means that the design changed after the ledger opened. RV-005 shows the same, and SL-002 locked.

**Sharp edge in `doctrine design apply`:** a top-level `acceptance` records `design-accepted`. When disposing a question, put `acceptance` inside
`dispose` for a new record, and leave it out otherwise. In one batch, a node cannot need another that sorts after it as text (`inq-10` before
`inq-9`).

## 2026-12-16: Codex review, and the end of polling zmx

- `gpt-6.2-sol` verified F-1 to F-4, raised F-5 to F-12 and withdrew F-6. All seven that remain held up when checked against zmx's source or
  the design.
- **User's ruling on F-9:** the broker watches the session's process instead of polling `zmx list`. DEC-006 and DEC-009 are amended. The zmx
  behaviour noted elsewhere in this file now matters to the launcher only.
- **`zmx list` can delete a live socket** (zmx 1.0.2, scratch `ZMX_DIR`). A socket that was bound and not yet listening was refused, shown as
  `status=cleaning up`, and deleted. zmx's `createSocket` binds and then listens, so a starting session passes through that state. Not reported upstream.
- **Process against session** (scratch `ZMX_DIR`): `zmx kill` and a killed daemon end both at once. A hung daemon leaves the process running.
  `exec` keeps the pid and start ticks.
  If the shell exits while a background job ignores the hangup, the session stays listed and the ended process keeps its pid (state `Z`). zmx
  clears it away 0.5 s after the session ends. So the pid disappears only after the session has.
- For 26 real sessions the process started within 1 s of zmx's `created`.
- "No sessions found" goes to stderr, with exit 0.
- **Second round:** F-5 and F-7 to F-12 verified. F-13 to F-20 raised, against the new rules. F-17 and F-20 are accepted as limits.
- **The session's process can be the launcher itself:** in `flakes.1` it is the `bwrap` that the launcher became.
- Linux 7.3.8: an ended, unreaped process has state `Z` and 1 thread; one whose first thread ended while another works has `Z` and 2.

## 2026-12-16: is another review pass needed? (written after RV-007 concluded)

No. Four Codex rounds raised 16 findings (F-5 to F-20), and the last two rounds raised none. The parts that changed most, retirement and
the run ID, were each attacked after they changed. What is left is better tested in code than argued about: that `/proc` reads, the
advisory lock and the directory handle behave from SBCL as the design says. A further pass would be worth it if the plan changes how a launch
is retired, or when step 5 builds wakes on the preferred adapter.

## 2026-12-16: drafting

- **User's ruling (inq-12):** the latest registration also replaces the project and worktree. Added to DEC-005.
- **One locked database connection works for many threads** (DEC-011). Trial: 50 threads, 2000 transactions, no errors, binding
  `pomo:*database*` in each thread. `docs/development.md` says that each thread needs its own connection. Reword it.
- **More zmx 1.0.2 behaviour** (scratch `ZMX_DIR`):
  - A missing directory: `zmx list` creates it, says "no sessions found" and exits 0.
  - A directory that it cannot create (`/proc/nope`): `zmx list` hangs. It was stopped after more than 60 s.
  - The session's server was killed: one list shows `err=ConnectionRefused status=cleaning up` with no pid, and the next lacks the name.
  - Names may hold spaces and `@`, but not `/`.
- **For the remaining sections, shown to the user as proposals:** one random ID both matches a reply and makes a retry safe; `hello` says
  whether the adapter can be woken and whether that needs a conversation ID; the main-session rule runs in the client.
- **User's ruling (inq-13):** layers, and facts and effects from a pure core, without a framework. DEC-012. Facts are
  complete, so that the v0.2 journal can append them as events.
- **A pi review of sections 1 and 2**, passed on by the user. All 13 findings are folded in, some with another remedy: an unreadable line in
  `zmx list` is ignored, because a newline in a command splits an entry (tested). Rejected: the nit that the range DEC-003 to DEC-011 skips
  DEC-004, and the claim that the fake zmx needs the runtime directory.
- **Second pi review, all six sections.** Folded in, above all: the check retries missing sockets and unfinished deletions, its input table is
  complete, and the core returns the new memory. Accepted as limits instead of fixed: reports out of order, the launcher's time limit, zmx's
  text output. Tested: opening a named pipe blocks, and only `shutdown` wakes a thread that is reading a socket (SBCL).
- **JSON differences between jzon and Node** (tested): Node accepts half a surrogate pair, jzon does not. Both accept U+0000, which PostgreSQL
  text cannot hold. `1e400` makes jzon raise `floating-point-overflow`, not a parse error.
- **Accepted as low risk, shown to the user:** a conversation switch while the broker is down is lost until the next prompt.

## 2026-12-16: the plan

- Two fresh pi reviewers attacked it, twice each: RV-008 (is every commitment claimed?) and RV-009 (order, feasibility). All 26 findings were valid
  and are fixed.
- Checked: the Nix name is `jzon`, and its ASDF system is `com.inuoe.jzon`. Node 24.22.3 has `process.execve`, which keeps the pid.
- SBCL 2.6.9 has `fcntl` locks, `O_NOFOLLOW`, `O_NONBLOCK` and `socket-shutdown`, but no accessor for a socket's receive time limit.
- The research advisory says stale only because the scope changed and `design.md` was added.

## Implementation run

### Preflight, 2026-12-16

Started from 8d75abb with a clean tree. Both forms were already approved. The same script ran on the host and in both forms.

| | Host (`nix develop -c`) | pi write form | pi read form |
|---|---|---|---|
| fmt-check, typecheck, lint-ts, lint-lisp, test, gate | all exit 0 | all exit 0 | all exit 0 |
| Tests, and the gate's time | 7 of 7, 3 s | 7 of 7, 2 s | 7 of 7, 3 s |
| Repository root | writable | writable | read-only |
| `XDG_RUNTIME_DIR` | `/run/user/1000` | unset | unset |
| `git` | real | guarded | guarded |

- **No failure occurs in the sandbox only.** No form change is needed.
- In both forms: node 24.22.3 with `process.execve`, SBCL 2.6.9, a Unix socket under `/tmp`, and jzon with `CL_SOURCE_REGISTRY` unset all work.
- **The real `zmx` is on `PATH` in both forms.** It was not run. The safety rule about the fake one applies there too.
- **`python3`, `flock` and `setsid` are missing in both forms.** The host has them from outside the flake. Tests and scripts must not use them.
- **The write form's `/tmp` is its own:** empty at the start of a run, so each run starts its own dev database. Nothing in `/tmp` passes between
  runs or to the host. The read form was not checked for this.
- The sandbox has its own PID namespace, with about 7 processes.
- pi keys last as long as the server and other sessions use them. Give each key a prefix of its own.
- Background tasks are on. A spawned agent wakes its parent by a notification.

### PHASE-01, 2026-12-16

Gate on the final tree: exit 0, 4 s. Core suite 511 checks, broker suite 7.

| Control (file restored byte for byte, checked with `cmp`) | Caught by |
|---|---|
| The namespace row moved below the boot row | `another-pid-namespace-is-unknown` |
| State `Z` counted as gone | `an-ended-process-not-cleared-away-is-present` |
| Fields counted from the first `)` | `a-process-name-may-hold-parentheses` |
| Spacing of the stat line not checked; a line cut off in field 22 accepted | `an-unreadable-stat-is-unknown` |
| An unused variable added to the core | `just lint-lisp` exits 1 |
| A `pomo:` symbol added to the core | `just test-core` exits 1: the package does not exist |
| The check on exponents removed | `a-huge-exponent-is-refused-at-once` hangs (stopped after 100 s) |

- **`conclude` read by hand:** three clauses return `:gone`, in the order of the design's table. Bad input from a caller signals an error. An
  irregular or cut-off stat line is unknown.
- **jzon 1.1.4 can be made to hang by one short line.** It computes 10 to the exponent before it finds a number too large: `1e10000000` took 48 s.
  `core/json` refuses exponents of four digits or more first. A long run of digits is slow too: 300,000 digits took 3 s.
- jzon refuses a lone first half of a surrogate pair but accepts a lone second half. `core/json` refuses both. Of two equal keys, the last wins, as in JavaScript.
- **ASDF misses an edit made in the same second as the last build.** A control that breaks and restores a file quickly then tests the wrong
  code. Wait over a second before and after each edit. `just lint-lisp` always recompiles.

### PHASE-02, 2026-12-16

Gate on the final tree: exit 0, 4 s. Core suite 1015 checks, broker suite 7. 84 examples.

| Control (files restored, checked with `cmp`) | Caught by |
|---|---|
| Unknown fields accepted | `an-unknown-field-is-a-bad-message`, `a-hook-refuses-instance-started-and-wake`, `every-invalid-request-gets-its-code` |
| A hook judged by the rules for adapters | `role-is-adapter-or-hook`, `every-valid-request-is-accepted` |
| Only jzon's own errors caught while parsing | `any-parsing-condition-is-bad-json` |
| A bad `id` repeated in the error | `an-error-without-an-id-says-null` |
| `valid-answers/` moved away. A `.txt`, a hidden file, a file without a type, and a directory of an unknown code added. | the three `every-…` tests of the examples |

- **Not covered by the examples:** that a client ignores unknown fields in an answer. An example of it would be one that the broker never sends, so
  PHASE-09 needs a test of its own.
- **200 characters means code points.** JavaScript's `length` counts an emoji as two. There is an example on each side of the limit.

### PHASE-03, 2026-12-16

Gate on the final tree: exit 0, 4 s. Core suite 1274 checks, broker suite 7.

Sixteen controls on the final code, with 1.5 s before and after each edit. Both files were restored (`cmp`, and the same SHA-256 afterwards).

| Control | Caught by |
|---|---|
| Unknown retires a live launch; deletes the files of one that is not stored; registers one | `unknown-retires-nothing` |
| Gone without a good file deletes | `nothing-stored-and-no-good-file-does-nothing` |
| A retired launch treated as live by a check | `a-retired-launch-never-becomes-live` |
| A file that names another process accepted | `a-file-naming-another-process-changes-nothing`, `a-hello-without-a-good-file-starts-no-run` |
| The file's process checked before the stored one | `the-stored-process-is-checked-before-the-files` |
| Files deleted before the socket closes; evidence always `process-ended` | `a-gone-launch-retires` |
| `run-started` without the cleared conversation | `a-new-run-replaces-the-facts`, `another-run-clears-the-conversation` |
| `launch-registered` without the start ticks | `a-present-launch-is-registered` |
| The run of a report ignored | `a-report-from-an-earlier-run-is-refused` |
| A `hello` to a retired launch accepted | `a-retired-launch-answers-retired` |
| An earlier run's adapter preferred for its later `started` | `an-earlier-runs-adapter-is-never-preferred` |
| Between equals, the first to connect preferred | `between-equals-the-last-to-connect-is-preferred` |
| A hook attaches | `a-hook-does-not-attach`, `a-hooks-hello-does-not-attach` |

- **Read by hand:** `launch-retired` and `:close-socket` come from one clause of `decide-check`: a live row and `:gone`. `:delete-files` comes from three: a retired
  row, that same clause, and no row with a good file and `:gone`. No request reaches any of them.
- **For PHASE-07 and PHASE-12:**
  - The process to look for comes from `process-to-check`, and only from there. `decide` cannot tell which process a conclusion is about.
    Without a row and a good file it returns NIL: pass `:unknown` to `make-check`.
  - `names-another-process-p` tells that a file is bad for this reason, so that the broker can log it.
  - Check only launches that are live or have a registration file. Every check of a retired one asks for its files to be deleted.
  - If closing a socket fails after a retirement, no later check asks for it again: the design's table only deletes files then (RV-012 F-7).
  - The lists that `decide` returns may be literal constants. Do not change them in place.
  - An error that `read-request` returns is no input of `decide`. The broker answers it and closes by `closes-connection-p`.

### PHASE-04, 2026-12-16

Gate on the final tree: exit 0, 5 s. Core suite 1274 checks, broker suite 100.

Controls on `broker/store.lisp` and the migration, each restored byte for byte, with 1.3 s before and after each edit:

| Control | Caught by |
|---|---|
| The lock taken after the migrations | `a-locked-database-is-not-migrated` |
| A migration's statements outside the transaction; no transaction at all | `a-failed-migration-leaves-nothing` |
| The number recorded after the transaction | `a-migration-that-cannot-be-recorded-leaves-nothing` |
| `*database*` not bound | `another-thread-can-use-the-store` |
| The connection left open after a failure | `a-store-that-fails-to-open-frees-the-lock` |
| A newer database accepted; files in the wrong order; two files with one number | `a-newer-database-is-refused`, `migrations-run-in-order`, `migration-files-have-a-number-of-their-own` |
| A retired row changed | `a-retired-launch-keeps-its-row` |
| A new run changes `registered_at` | `a-new-run-keeps-the-first-registration-time` |
| A null conversation read as a value; start ticks clamped | `each-fact-is-read-back` |
| The check on `conversation_at` removed | `the-launches-table-has-its-constraints` |

- **Postmodern:** it sends NIL as `false`, and reads null as `:null`. One call executes one statement only, so `pomo:read-queries` splits a migration. It
  ignores what follows an empty statement (`;;`).
- **For PHASE-07:**
  - `with-store-transaction` around `read-launch`, `decide` and `store-fact`. If its body handles a database error itself and returns, PostgreSQL rolls
    back at the commit and nothing signals. So let database errors leave the body.
  - The store has no function that lists the live launches yet. The check needs one.
- **For PHASE-08:** `connect` takes a socket directory only. `open-store` connects, takes the lock and migrates, in that order.

### PHASE-05, 2026-12-16

Gate on the final tree: exit 0, 6 s. Core suite 1276 checks, broker suite 212. The broker suite ran six times in a row without a failure on the final tree, and
before the repairs of RV-014 once in pi's sandbox, where pid 1 is our own process.

Controls on `broker/runtime-files.lisp` and `broker/processes.lisp`, restored byte for byte (the same SHA-256 afterwards):

| Control | Caught by |
|---|---|
| The registration deleted before the directory | `an-occupied-directory-keeps-its-registration` |
| Links followed when opening | `a-link-is-not-followed`, `a-linked-launch-directory-is-not-followed`, `a-linked-lock-file-is-refused` |
| The socket deleted by its path instead of in the open directory | `a-linked-launch-directory-is-not-followed` |
| The directory deleted with what is in it | `an-occupied-directory-keeps-its-registration` |
| A missing directory taken as a failure | `an-interrupted-deletion-is-finished` |
| The open waits for a named pipe; any kind of file read | `a-named-pipe-is-skipped`, `a-directory-is-no-registration` |
| One octet too many accepted | `a-large-file-is-refused` |
| No lock taken | `one-broker-for-each-directory` |
| The modes left to the umask; modes of existing directories changed | `modes-ignore-the-umask`, `existing-directories-are-left-alone` |
| A fallback directory; dot files reported | `there-is-no-fallback-directory`, `registered-launches-are-listed` |
| EPERM taken for a missing process | `a-process-of-another-user-is-not-absent` (on the host only) |
| A large pid cut down to 31 bits | `a-pid-that-no-process-can-have-is-not-absent` |
| The stat read as UTF-8 | `a-name-may-hold-any-octets` |
| ESRCH taken for another failure | `a-cleared-away-process-is-gone` |

- **Read by hand:** `:no-process` comes from one place, `signal-result`, for ESRCH only. Three calls delete: `unlinkat` of `postal.sock` in the open directory of the
  launch, `rmdir` of that directory, `unlink` of the registration. Nothing else in the broker deletes a file.
- **The stat is decoded as Latin-1.** Linux cuts a process name after 15 octets, also inside a character, so a name in UTF-8 can become invalid by itself.
  Decoded as UTF-8, such a launch would be unknown for good and never get a socket.
- **For PHASE-07:**
  - A bad file's time has whole seconds, and a file system may use an inode again at once. A file that is corrected and broken again within a second can look the
    same. So forget what was logged about a launch's file as soon as a check finds it good or gone.
  - `registered-launches` gives the launches with a file and the bad names. `read-registration` gives the bad content. An error of `registered-launches` means that the
    directory itself cannot be read.
  - `delete-launch-files` returns the reason when something remains, and never signals for a failed system call.
- **For PHASE-08:** keep the descriptor that `take-directory-lock` returns, and never open `broker.lock` anywhere else.

### PHASE-06, 2026-12-16

Gate on the final tree: exit 0, 9 s. Core suite 1276 checks, broker suite 377. On the final code the broker suite passed 50 times in a row (289 s), and 6 more times with
128 busy loops on the machine's 32 processors.

The first attempt at 50 runs failed in its first run. The test `a-client-that-leaves-before-its-answer` waited until no connection thread was left, which was also true before
the server had accepted the client. It now waits for the handler's note.

**What works in SBCL 2.6.9** (tried in a script first):

- A whole deadline: `sb-sys:wait-until-fd-usable` with the seconds that remain, worked out again before each read and each write that does not block. No socket option is needed.
- `shutdown` wakes a blocked `accept` with EINVAL, but `accept` still returns the connections that were queued before it. So the accept thread asks under the lock whether the launch is still open.
- `fchmod` on the socket before `bind` gives the file mode 0600 less the umask. `chmod` after it, before `listen`, gives back what the umask took. The umask itself, which all threads share, is never changed.
- `bind`, `chmod` and `unlink` work on `/proc/self/fd/N/postal.sock`, with N the launch's directory, opened without following a link.
- SBCL ignores SIGPIPE already. Each send has MSG_NOSIGNAL as well.
- A client that leaves without reading its answer makes the next read fail with ECONNRESET. That is no error.
- SBCL closes a forgotten socket when it collects garbage, perhaps when its number belongs to another file. `close-descriptor` cancels that.

Controls on the final `broker/socket-server.lisp`, with 1.5 s before and after each edit, and the same SHA-256 afterwards:

| Control | Caught by |
|---|---|
| `close` without `shutdown`; only the listener, or only the connections, left out | `closing-ends-the-waiting-threads`, and every other test that has a connection or a thread left at its end |
| A failing `shutdown` signals | `a-socket-that-fails-to-close-is-forgotten` |
| A slot not freed; freed after the client sees the end | `slots-are-freed-however-a-connection-ends`, `a-silent-client-is-closed` |
| The place not given back when no thread can start; only after an `error` | `a-thread-that-cannot-start-leaves-nothing-behind` |
| The first line's deadline restarted with each octet; none; kept after the first line | `a-trickling-client-gets-no-more-time`; `a-silent-client-is-closed` |
| The answer's deadline restarted with each part; none | `a-slow-reader-gets-no-more-time`, `a-client-that-does-not-read-is-closed` |
| The accept thread's end not noticed | `a-dead-accept-thread-closes-the-launch` |
| A line held whole before it is measured; the limit one octet lower; the large buffer kept | `a-two-mebibyte-line-is-refused`, `a-line-of-one-mebibyte-passes` |
| SIGPIPE raised; a client that leaves counted as an error | `a-client-that-leaves-before-its-answer` |
| A connection accepted while closing is served | `a-connection-accepted-while-closing-is-closed` |
| Buffered lines delivered after the close | `a-closed-launch-delivers-no-further-line` |
| The closing thread closes the connections itself | `closing-does-not-wait-for-a-busy-handler` |
| Backlog 16; 63 or 65 connections; a refusal without its reason; other default limits | `the-backlog-is-128`, `the-65th-connection-is-refused`, `the-limits-are-five-seconds-by-default` |
| No `fchmod`; no `chmod`; neither | `the-socket-mode-ignores-the-umask` |
| A link followed; the stale socket kept; a second open that replaces the first | `a-socket-is-not-opened-through-a-link`, `a-stale-socket-is-replaced`, `a-second-open-changes-nothing` |
| A handler's error not reported; only an `error` caught; an error of the report escapes (the last two end the whole run) | `a-failing-handler-ends-only-its-connection`, `a-failing-report-changes-nothing` |
| An ended connection goes on; a listener left open without a thread | `a-two-mebibyte-line-is-refused`, `a-thread-that-cannot-start-leaves-nothing-behind` |

- **Two controls passed at first, and the tests were corrected.** The deadline kept after the first line was caught only by luck, because two deadlines lay a millisecond apart. The large buffer was dropped for another reason.
- **Read by hand, no test:** that the cost of reading stays linear, that the queries take the lock, and that the buffer is pinned while it is read into.
- **For PHASE-07:**
  - `open-launch-socket` and `close-launch-socket` return NIL, or the text of what failed. They never signal for a failed system call, and wait for no client. The text for one lasting
    problem holds no changing part, so it can be compared. It names no launch.
  - The report function gets a launch ID and a text. It is called from the server's threads, never under the server's lock. A launch whose accept thread ended is closed, connections included, and the next check opens it
    again. When the process has no descriptors left, that happens at each check.
  - `socket-open-p`, `open-launch-socket` and `close-launch-socket` may be called with the state lock held: the server's lock is never held while anything of the caller's runs.
- **For PHASE-12:**
  - The handler gets the launch ID and a `connection`, in a thread of its own, and loops over `next-line` and `answer`. The connection is good as the name of an attachment (`eql`). When the handler returns, the connection closes: detach in an `unwind-protect`.
  - `next-line` answers `hello-required` (no line in time) and `too-long` itself. `answer` ends the connection by `closes-connection-p`. The broker answers everything else, `internal` included. An error that leaves the handler closes the connection without an answer.
  - Never call `answer` with the state lock held: it can wait 5 s. `next-line` waits without limit after the first line.
  - One line that was found just before a close can still reach the handler after it. The row decides what it gets.
- **For PHASE-08:** to stop, close each of `open-launches`. Nobody waits for the threads: one that parses a long number goes on for seconds. So do not let `exit` wait for threads (SBCL waits up to 60 s by default).

### PHASE-07, 2026-12-16

Gate on the final tree: exit 0, 12 s. Core suite 1276 checks, broker suite 681. On the final code the broker suite passed 20 times in a row (191 s).

41 controls on the final `broker/broker.lisp` and `broker/store.lisp`, with 1.4 s before and after each edit, and the same SHA-256 afterwards. Each one failed the whole broker suite:

| Control | Caught by |
|---|---|
| The memory replaced before the commit; before the facts are stored; never | `a-failure-before-the-commit-keeps-the-memory` |
| The memory replaced after the facts are logged | `the-memory-is-replaced-under-the-lock` |
| Effects carried out under the lock; in reverse; the process observed before the lock; the live launches listed without it | `the-path-keeps-its-order` |
| The file read before the lock | `a-failure-before-the-commit-changes-nothing`, `the-path-keeps-its-order` |
| A fact logged before the commit; no transaction | `a-failure-before-the-commit-changes-nothing`, `a-lost-connection-ends-the-check` |
| `:gone` in place of `:unknown` where no process was looked for | `a-process-that-is-not-known-changes-nothing` |
| The conclusion taken from the file's process when a row is stored | `the-stored-process-decides`, `a-launch-of-another-namespace-is-left-alone` |
| The row cached | 20 tests, `the-next-check-finishes-a-retirement` among them |
| A lost connection taken for a bad launch; `usable-p` always true; `usable-p` asked without the lock | `a-lost-connection-ends-the-check` |
| A bad launch ends the check; a stored ID that is refused ends it | `a-bad-launch-does-not-stop-the-check` |
| Any serious condition taken for a bad launch | `only-an-error-makes-a-bad-launch` |
| Registrations that cannot be listed end the check | `unreadable-registrations-stop-no-live-launch` |
| Effects end at the first failure; an effect's error leaves the path; only the first failure logged | `a-failed-effect-does-not-stop-the-next` |
| Retired launches checked; live ones, or those with a file, not checked; a launch checked twice | `each-launch-is-checked-once` |
| Problems never forgotten; never remembered; remembered only when logged; a bad file known without its inode or its time | `a-lasting-problem-is-logged-once` |
| All problems of one launch under one key | `a-lasting-problem-of-a-launch-is-logged-once` |
| A file that names another process not logged | `the-stored-process-decides`, `a-lasting-problem-is-logged-once` |
| Control characters logged; a null written otherwise; a failing log escapes; the server's reports dropped | `a-log-line-is-one-line`, `each-fact-is-one-log-line`, `a-failing-log-changes-nothing`, `a-report-of-the-server-is-logged` |
| Empty memory entries kept | `a-failure-before-the-commit-keeps-the-memory` |

- **Traced by hand, every value that reaches `make-check`:** it is called in one place, `read-check`, under the lock and inside the transaction. The registration is the one just read for this launch ID. The conclusion is
  `conclude` of the process that `process-to-check` returns, with an observation of that same object's pid, made in that call. Nothing is kept from one launch or check to the next. An error in any of it leaves the transaction.
- **A failed commit is a real one in the tests:** a deferred constraint trigger raises an exception while PostgreSQL commits. A lost connection is a real one too, ended by `pg_terminate_backend`.
- **Left by the design:** a launch that retires without a registration file, and whose directory cannot be deleted at that moment, is in neither list afterwards. Its directory stays until the next reboot. The same happens to such a launch when the
  broker stops between that commit and the deletion.
- **For PHASE-12:**
  - A request enters by `(change-launch broker launch-id make-input)`. MAKE-INPUT gets the state, under the lock and inside the transaction, and returns the input for `decide`. A `hello` reads the registration there:
    `(make-hello-received connection hello (values (read-registration directory launch-id)))`. `values` matters: the second value is the bad file.
  - Its bad file needs no log line: the next check logs it.
  - `carry-out` knows the check's three effects. Add `(:answer connection answer)` and `(:close-connection connection)` there. Until then they come back as failed effects. Effects run without the lock, so `answer` may wait there.
  - `change-launch` returns a list of `(name . reason)` for the effects that failed, and signals what went wrong before the commit: that is the case for `internal`. Never handle an error inside MAKE-INPUT.
  - `decide` signals an error for a request of a launch without a row. A connection's end is `(make-connection-closed connection)`, also for a retired launch. Attachments that are never detached stay in memory.
  - `make-broker` takes the handler: a function of the broker, a launch ID and a connection. If it becomes a function of this module, drop the argument.
  - A connection thread needs no special case for a lost database: the next check ends the broker.
  - The log function can come from any thread, one call at a time. `log-line` makes each text one line.
- **For PHASE-08:**
  - `(make-broker store directory handler log &key hello-limit answer-limit)` and `(check-launches broker)`. Only one thread may check, and the first check does all the work of a start.
  - What leaves `check-launches`: any error while the live launches are listed; an error in a launch's change when `usable-p` then says that the connection is lost or stuck in a failed transaction; any condition that is not an `error`. Each must end the broker.
  - **An interrupt between the commit and the last effect loses work until the next check.** For a retirement it also leaves the socket open, because the table does not ask again. So SIGTERM must not unwind the check thread there.
    Let the check end, and only then close the sockets: a check that still runs would open them again.
  - A log that blocks stops every change, because facts are logged under the state lock.

### PHASE-12, 2026-12-16

Gate on the final tree: exit 0, 15 s. Core suite 1276 checks, broker suite 903. On the final code the broker suite passed 50 times in a row (571 s), and 4 more times (6 before the last test edits) with 128 busy loops on the machine's 32 processors.
While another session loaded all processors, the gate took 29 and 39 s.

**How a connection lives:** the accept thread gives it a thread, which runs `serve-requests`. Each line goes through `read-request`. A `hello` or a report then takes `change-launch`, whose effects answer it. The run of an accepted `hello` is a variable of that
thread. However the thread leaves, `detach-connection` takes the same path last.

39 controls on the final `broker/broker.lisp` and `broker/socket-server.lisp`. Each ran in a copy of the tree below the scratchpad, so the repository's files never changed (same SHA-256 before and after). Each failed the whole broker suite:

| Control | Caught by |
|---|---|
| The file read before the lock | `a-replaced-file-never-loses-to-the-older-run` |
| The memory replaced before the commit | `a-failed-request-changes-nothing` |
| The file read, or applied, for a report as well | `a-report-does-not-read-the-file` |
| The file not read for a hook; not read for an adapter | `a-hook-can-bring-the-new-run`; `a-failed-request-changes-nothing` |
| The stored run used in place of the connection's | `a-report-of-an-earlier-run-answers-old-run` |
| No detach; none after an error; the launch's newest connection detached instead | `an-adapter-attaches-and-detaches`, `a-connection-detaches-however-it-ends`, `a-late-detach-removes-only-its-own-attachment` |
| A failed detach not kept; kept only after an `error`; lost when it fails again; not logged; not done by the check; the memory changed without the path | `a-failed-detach-is-done-by-the-next-check` |
| A failed detach kept without the lock | `a-failed-detach-is-kept-under-the-state-lock` |
| A detach that succeeded is kept; the list never emptied | `an-adapter-attaches-and-detaches`, `a-failed-detach-is-done-by-the-next-check` |
| `internal` with the condition's text; without the `id`; not logged; closing the connection; a bug in `read-request` not caught | `a-bug-answers-internal` |
| An answer sent under the lock | `answers-are-sent-without-the-state-lock` |
| A failed answer ignored; answered `internal`; not logged; logged under another name | `an-answer-that-fails-undoes-nothing` |
| A client that has left counted as a failure | `a-client-that-leaves-early-is-no-failure` |
| A refused `hello` counts; one answered `internal` counts; every connection counts as greeted | `a-refused-hello-does-not-count`, `a-bug-answers-internal` |
| A second `hello` accepted; the run forgotten after a report | `a-second-hello-changes-nothing`; `a-report-of-an-earlier-run-answers-old-run` |
| `end-connection` without effect; the value of `answer` taken for a reason; the limits not passed on | `a-connection-detaches-however-it-ends`; most request tests; `a-silent-client-is-asked-for-a-hello` |

**Interleavings** (the open follow-up RV-016 F-13). Each has a test that stops one thread at a known step and proves with SBCL's own record that the other waits for the state lock, where one must:

| Interleaving | Test |
|---|---|
| A request waits for the lock while its launch retires | `a-request-that-waits-while-its-launch-retires` |
| A `hello` attaches just before the retirement | `an-adapter-that-attaches-just-before-the-retirement` |
| A line read before the close, handled after it | `a-line-read-before-the-close-is-handled-after-it`, for a retired and for a live launch |
| A socket opened again while a connection of the old one has not detached; an adapter that reconnects before its old connection has | `a-late-detach-removes-only-its-own-attachment` |
| Two readers of two versions of the file | `a-replaced-file-never-loses-to-the-older-run`, for two `hello`s, a `hello` and then a check, and a check and then a `hello` |

An attachment cannot be added after its detach: only the connection's own thread attaches it, and that thread detaches it last.

- **When the detach fails,** it is logged, and the connection is kept on a list. Each check takes that list and tries again, along the same path, also for a launch that has retired. Without the database the next check ends the broker. Until then the attachment stays, for a second or so.
- **Tests that used a thread and the broker's own database connection at once** would have mixed two queries on it. So the current connection inside `with-broker` is now an observer, which sees only what is committed.
- **Two helpers with one name load without a warning.** A second `await-no-connection` made a new test pass its wait at once. Lint does not count redefinitions.
- **For PHASE-08:**
  - `(make-broker store directory log &key hello-limit answer-limit)`: there is no handler any more. The keys go to `make-socket-server`, where the defaults are.
  - A connection thread can be in a change, or waiting for the lock, when the sockets close. It finishes that change and then detaches, which is one more transaction. So after `close-launch-socket` the store may still be in use: closing it at once makes those threads log failures. Take the state lock before closing the store, or just exit.
  - A failed detach at the end of the broker needs nothing: the memory goes with the process.
- **For PHASE-09:**
  - `internal` leaves the connection open and changes nothing; the same request can be sent again. After an `internal` answer to `hello`, say `hello` again before anything else.
  - `retired` may not arrive: when the launch's sockets are closed first, the client sees only the end. A connection can also end without an answer to a request that was carried out. Sending a report again is harmless.
  - A `bad-message` answer to `hello` leaves the connection open, without a time limit, but any other request then gets `hello-required` and the end.

### Repairs of RV-018 F-2 and F-3, 2026-12-16

Gate: exit 0, 17 s, load average about 6. Core suite 1276 checks, broker suite 946. On the final code the broker suite passed 20 times in a row (258 s).

- **A lost reply to COMMIT (F-2).** When an error leaves `change-launch`, `change-by-request` logs it and asks `store-usable-p`, under the state lock. If the store works, the client gets `internal`. If not,
  its connection ends without an answer. The check asks the same function.
- **A condition that cannot be printed (F-3).** `condition-text`, in `broker/condition-text.lisp`, is the one place that makes text from a condition. It gives the type when printing fails. Every handler in `broker.lisp`,
  `socket-server.lisp` and `runtime-files.lisp` uses it.
- **How the test loses the reply:** `call-losing-the-reply-to-commit` lets the broker's real COMMIT finish, ends the server's process, and then makes one more query on the dead connection. So the broker gets the driver's own error in
  place of the reply. The test reads the committed row over another connection. The reply does arrive at the driver, but the broker never sees it.

14 controls on the final code, each in a copy of the tree below the scratchpad. Each failed the whole broker suite:

| Control | Caught by |
|---|---|
| A lost store answered `internal`; not logged; the connection left open | `a-lost-reply-to-a-commit-ends-the-connection` |
| Every failed request ends the connection | `a-failed-request-changes-nothing`, `a-bug-answers-internal` |
| `usable-p` asked without the lock | `a-lost-reply-to-a-commit-ends-the-connection`, `a-lost-connection-ends-the-check` |
| The condition printed directly in `carry-out` | `an-answer-that-fails-undoes-nothing`, `a-failed-effect-does-not-stop-the-next` |
| The same for a failed request; a detach | `a-bug-answers-internal`; `a-failed-detach-is-done-by-the-next-check` |
| The same for a launch's check; the listing of the registrations | `an-error-without-a-text-does-not-stop-the-check` |
| The same in `report`; in `reason-of` | `a-thread-that-cannot-start-leaves-nothing-behind` |
| `condition-text` handles `error` only | `a-condition-text-never-fails` |
| `condition-text` handles nothing | seven tests |

The two uses in `runtime-files.lisp` have no control: only system call errors reach them, and those can be printed.

- **For PHASE-08:**
  - `check-launches` and a connection's thread may both find the store lost. The connection's thread only ends its connection. The check signals the error, and that must end the broker (EX-3).
  - A fact whose COMMIT lost its reply is in the database but **not in the log**. Only "a request failed" is.
  - The script that starts the broker must use `condition-text` for an error that it logs before it exits.
  - New criteria: EX-6, VT-4, VT-5 and VT-6. The admission rule belongs where `change-launch` takes the state lock, so that it holds for requests, checks and detaches alike.

### PHASE-08, 2026-12-16

Gate on the final tree: exit 0, 28 s, load average about 35 and falling (29 s at 4). It took 17 s before this phase. Core suite 1276 checks, broker suite 1061. On the final code the broker suite passed 50 times in a row (1280 s), and 5 more times
with 128 busy loops on the machine's 32 processors.

**The start** (`broker/main.lisp`): handlers for SIGTERM and SIGINT that end the process at once; directories and `broker.lock`; connection, database lock and migrations; handlers that ask for a
stop; "the broker has started"; the first check. **The main thread does the checks.** So whatever leaves them ends the program, and they have ended before the sockets close.

**The stop** (`stop-broker` in `broker/broker.lisp`):

1. The signal handler sets a flag and writes one octet to a pipe, which ends the wait between two checks. It takes no lock, because any thread may run it.
2. `with-turn` looks at the flag once it holds the state lock. From then on no request, check or detach starts a transaction. A refused request sees its connection end, and the client sends it again.
3. When the check has ended, the main thread takes the state lock once. So the change in progress has been committed or has failed. This has no limit.
4. It waits until each committed change has its effects, at most as long as the answer limit.
5. It closes the sockets and ends the process with `_exit`, which waits for no thread.

| Case | What happens |
|---|---|
| A second SIGTERM | Nothing more |
| SIGTERM during the start | Exit 0 at once. PostgreSQL undoes the migration that was not committed. While SBCL still loads the code, SBCL's own handler ends it. |
| SIGTERM while the check sleeps | The pipe ends the sleep |
| SIGTERM when the database is lost | If the check fails, exit 1, also during a stop. If no check needs the database any more, exit 0. A request that was not committed gets no answer. |
| A request waits for the state lock | It is refused when it gets the lock |
| The output is full, or a terminal was stopped | Log lines are lost, and the broker goes on |
| The output is closed | The same. No exit, and the exit code later is right. |
| The database hangs without being lost | The check waits with it, and so does a stop. The supervisor has to kill the broker. The design names no limit. |

48 controls on the final code, each in a copy of the tree below the scratchpad. Each failed the whole broker suite:

| Control | Caught by |
|---|---|
| Migrations before the database lock; the directory lock after the connection, closed again, or not taken; the directories not created | `a-second-broker-on-the-database-exits-before-migrating`, `a-second-broker-on-the-directory-exits` |
| The script does not load the broker | eight process tests |
| SBCL's own handlers; only during the start; SIGINT left to SBCL | five process tests; `sigterm-during-the-start-ends-it`; `a-full-or-closed-log-holds-nothing-up` |
| The flag not set; no octet in the pipe | `sigterm-exits-cleanly-and-keeps-the-files`, `sigterm-finishes-the-transaction` |
| Sockets closed by the handler; before the change in progress has ended; the state lock not taken by the stop | `sigterm-finishes-the-transaction`; `a-stop-waits-for-the-change-in-progress` |
| Transactions admitted after the stop: all, only the changes, only the list of live launches; the flag read before the lock is taken | `a-stop-answers-what-is-committed-and-starts-nothing`, `a-stop-waits-for-the-change-in-progress` |
| A refused request left without an end | `a-stop-answers-what-is-committed-and-starts-nothing` |
| Effects not waited for; counted after the lock is released; counted as yes or no; one left out; not counted down after a storage-condition | `a-stop-waits-for-every-change` and others; `an-effect-that-fails-does-not-hold-up-the-stop` |
| The stop waits for the connections' threads; has no limit; has a limit of its own | `a-stop-does-not-wait-for-a-parser`; `a-stop-waits-no-longer-than-the-answer-limit` |
| An exit that waits for threads | `sigterm-during-the-start-ends-it` |
| Exit 0 from the handler of failures, or after an unwind; no exit after an unwind | `a-stopped-check-ends-the-broker` |
| Only errors end the broker; only those of the main thread; a failed check repeated | `a-stopped-check-ends-the-broker`; `a-lost-database-ends-the-broker` |
| Files deleted by the stop | `sigterm-exits-cleanly-and-keeps-the-files` |
| The interval or the limits not passed on; the interval not read; a fixed one; no pause at all; other digits accepted | `the-arguments-reach-the-broker`, `the-checks-keep-their-interval`, `the-settings-come-from-the-environment` |
| The log waits, for good or a second; its errors escape; a long line not cut; two writers at once; SBCL's warnings written to the output | `the-log-never-waits`, `one-thread-at-a-time-writes-to-the-log`, `a-full-or-closed-log-holds-nothing-up` |
| The start line logged early | `a-second-broker-on-the-database-exits-before-migrating` and others, because it comes twice |

One more control passed, and is equivalent: without the look at `connection-ended` in `answer`, the write to the closed socket fails all the same.

- **A test of PHASE-12 failed by chance:** `a-line-read-before-the-close-is-handled-after-it` connected its client before it wrapped `next-line`. A thread that is already inside a function does not see a wrapper. Wrap first, then connect. 7200 runs passed afterwards.
- **The first 50 runs had one failure,** in a new test: `a-stop-waits-no-longer-than-the-answer-limit` read two facts one after the other and took them for one moment. It now waits for the server's own call that waits for room. All runs were repeated.
- **`sb-ext:with-timeout` signals no `error`.** FiveAM does not catch it, and the whole run ends without naming the test. Use `within`.
- **A fd-stream reads more than it is asked for,** also without buffering. To make room for one line in a pipe, use `read`.
- **PostgreSQL's warnings reach SBCL's error output:** "there is no transaction in progress" after a failed commit. The program sends that output nowhere, because it could wait.
- **`--script` and `--lose-on-corruption` are not for this broker:** the reasons are in `docs/development.md`.
- **VA-1:** done with `just run`, on a directory in `/tmp` and a scratch database. A second one exited with 1, and SIGINT ended the first with 0.
- **For PHASE-09:** when the broker stops, a connection can end without an answer to a request that it read. It was not carried out. Sending it again is right in every case.
- **For PHASE-10 and 11:**
  - Start: `sbcl --noinform --non-interactive --load broker/scripts/start.lisp`, with `CL_SOURCE_REGISTRY` from the `justfile`. Set `PGHOST`, `PGPORT`, `PGUSER`, `PGDATABASE` and `POSTAL_RUNTIME_DIR` **always**, and take
    `XDG_RUNTIME_DIR` out of its environment, because the broker falls back to the user's real directory. `POSTAL_CHECK_INTERVAL_MS` is the only other setting. The time limits have no variable.
  - The broker creates its directories. Wait for the line "the broker has started" on standard error. The sockets open in the first check after it, so then wait until a client can connect.
  - Stop: SIGTERM, then wait for the exit. 0 is a clean stop, 1 is everything else. `kill -9` is a crash, and the files stay in both cases.
  - **After a crash, PostgreSQL may hold the old broker's lock for a moment,** longer when that one waited for a lock of somebody else. A broker that starts then exits with 1 and "Another broker uses this database".
  - One start takes about 0.6 s, nearly all of it for loading the libraries. The gate has no room for many more. Share one broker between tests, start several side by side, or start them from a saved image.
  - A test that is killed leaves its broker behind unless something ends it. The Lisp tests give it an `--eval` form that ends it when its input closes.

### Repair of RV-018 F-1, and a faster gate, 2026-12-16

Gate on the final code: exit 0, 16 to 17 s three times, load average about 5. Before: 29 s at the same load. Core suite 1291 checks, broker tests 1065 (1002 inside one Lisp, 63
with the broker as a program). On the final code the broker tests passed 20 times in a row (15 to 16 s each), and 5 times with 128 busy loops on 32 processors (load about 130, 77 to 87 s each).

**A `/proc` of another PID namespace (F-1).** `stat` in `broker/processes.lisp` reads `/proc/self/status` first, and gives NIL unless `own-pid-namespace-p`, in `core/process.lisp`, finds
exactly one number in the line `NSpid`. `conclude` is unchanged.

- **One number cannot mislead.** The kernel lists the reader's pid from the namespace of that `/proc` inward to the reader's own. `/proc/self` exists only when the reader is in the namespace of that `/proc` or below it. So one number
  means the same level of the same line of namespaces. From a sibling or an inner namespace, `/proc/self` does not exist, and `observe` signals an error. Without PID namespaces in the kernel, or before Linux 4.1, the line is missing: unknown, and `ESRCH` still means gone.
- **The check and the stat are two lookups.** Somebody who mounts another `/proc` in the broker's mount namespace between them could still mislead one observation (RV-021 F-1, tolerated).
- **The test** copies its own Lisp with `clone` into new user, PID and mount namespaces, because the flake has no `unshare`. Before the repair it concluded `(:gone :process-ended)` about itself. It passes on the host and in pi's sandbox.
- **For PHASE-10: the launcher has the same trap.** A start time read from `/proc/PID/stat` of a foreign `/proc` belongs to another process, and the broker would later conclude gone about a live launch. The launcher must
  register nothing when its own `NSpid` has more than one number.

**The gate.** 25 of the 29 s were the broker's tests: 11 s for 11 tests that start the broker (about 0.6 s a start), 13 s for the others, mostly their waits. Now `lint-lisp` comes first, then everything else runs side by side.
The tests that start the broker are a suite of their own, `:program`. No test, limit or repeat changed, and each of these tests still uses `scripts/start.lisp`.

Controls, each in a copy of the tree. The rows with a part ran the whole gate:

| Control | Caught by |
|---|---|
| The rule removed; the number compared but the stat still used; the rule for pid 1 only | `the-proc-of-another-pid-namespace-tells-nothing` |
| The rule inverted | the same, and nearly every test with a live process |
| A missing or broken line counted as fine; only the first number read | `one-pid-means-the-readers-own-namespace` (core suite) |
| An unreadable status counted as fine | `an-unreadable-status-tells-nothing` |
| A format, type or eslint error | `fmt-check`, `typecheck`, `lint-ts FAILED` |
| A compiler warning | `lint-lisp`, before the parts start |
| A wrong line in the core, in the broker, in a process test | `test-core`, `test-broker`, `test-program FAILED` |

- **No Lisp compiles while the parts run:** the compiled files had the same times before and after.
- **Control-C** ends all parts. SIGTERM to `just` alone does not: the parts finish by themselves, as before.
- **For PHASE-09 to 11:** give a new group of tests a recipe of its own and add it to `gate-parts`. The gate takes as long as its longest part (`test-broker`, 15 s). A static check belongs in `static-parts`. A new Lisp suite must also be in `run-suites`.
  If starts become the limit, start brokers side by side or from a saved image. Neither was needed here.

### PHASE-09, 2026-12-16

Gate on the final code: exit 0, 16 s, load average about 4. Core suite 1291 checks, broker tests 1065, as before. Client: 54 tests, about 5 s. On the final code they passed 50 times in a row (load about 2) and 8 times with 128 busy loops on 32 processors (load 47 to 103, 8 to 9 s each).

**The client** (`client/`, about 560 lines without tests) has the five modules of design section 5 and no dependency. `openConnection` in `connection.ts` is one connection: it connects, says hello, and reports the acceptance, each answer and the end.
The adapter opens one after another, and the hook opens one. Requests without an answer are in one `Map`, whose order is the order of sending, so a resend needs no bookkeeping.

- **What Node does with a failed write:** it closes the socket at once, and an answer that had already arrived is lost. A delayed `destroy` alone does not help, because a stream with an error gives no more `data` events. `PatientSocket` waits two
  turns, and the documented option `onread` still gets what arrived.
- **`unref` does not cover a pending write.** Lines that the system has not taken keep the process alive. They may wait 300 ms, then the connection ends. The first repair ended it at once, and then 279 reports in one loop could never arrive, also with a healthy broker.
- **`socket.connect("65536")` means a TCP port.** Use `connect({ path })`.
- **`Buffer.slice` does not copy,** unlike `slice` of other arrays, and `onread` reuses its buffer.
- **`node --test` passes when its pattern matches no file.** The recipe sets `failglob`.
- **A hook's timer and socket must keep the process alive,** an adapter's must not: a process that only awaits a promise ends with code 13 when nothing else is left.
- **With the real broker,** by hand, on a directory in `/tmp` and a scratch database: an early report waited until the broker ran, a hook's report was accepted, another run and a run in upper case were refused, and the adapter connected again after a restart.

**Controls,** each in a copy of the tree: 79 changes to the client and 7 to the examples, the static checks and the recipe, all caught on the final code. Among them all that the charter names:

| Control | Caught by |
|---|---|
| Any of the three timers, or the socket, without `unref`; unread lines kept | `does not keep the process alive` |
| No listener for `error` | nine tests |
| An empty or blank path, a blank run | `a blank socket path means no connection`, `resolves to false without a connection` |
| A new ID, the reverse order, or nothing on a resend | `sends again with the same id, in order`, and others |
| A new `instance` or `started` in each `hello`; the same `id` in each | `keeps its instance across reconnects` |
| Requests before the `hello` is accepted; any result accepts it | `sends nothing but hello until that is accepted` |
| An unknown field rejected | `ignores unknown fields in an answer`, `ignores unknown fields and codes in answers` |
| UTF-16 units counted; half a pair sent | `allows 1 to 200 code points…`, `replaces half surrogates…`, `a text that is no conversation fails and is not sent` |
| The hook without a limit; its limit started again at the accepted `hello`; its timer not cleared, or `unref`ed | `gives up after the time limit`; `the time limit covers everything together`; `a process that only waits for it…` |
| Another default time, or a default not used | `the defaults are 500 ms and 10 s`, `the default is 1 s`, `the time limit runs on across reconnects` |
| Each condition of the main-session rule removed, also the one for an empty ID | `rejects every event that is not the main session's` |
| `valid-answers/` empty; an example without a builder; a `.txt` file | `accepts every valid answer`, `produces every valid request`, `rejects every invalid answer` |
| A request of the broker without an answer | `answers unknown-type to a request of the broker` |
| A rejection left unhandled | `a report that fails unseen does not end the process` |
| A type, lint or format error in `client/`; a failing client test; no test file | `typecheck`, `lint-ts`, `fmt-check`, `test-client FAILED` |

- **The red step:** the workers' tests were seen to fail with "not implemented" before the code existed. The rewritten ones met finished code. They were run afterwards against modules that throw, and each later test against the defect that it names.
- **For PHASE-10 and 11:**
  - Import `connectAdapter` from `client/connection.ts`, `reportConversation` from `client/report.ts`, `mainConversation` from `client/main-session.ts`. The rest is for the client itself.
  - Pass `process.env["POSTAL_SOCKET"]` and `process.env["POSTAL_RUN"]` as they are. The client reads no variable, and decides itself that blank means no connection.
  - The adapter never keeps its process alive. A stub harness needs something of its own that does.
  - The first `onState` comes just after `connectAdapter` has returned. `connected` means that the broker accepted the `hello`.
  - The second argument sets the times: `{ retry, answer }` for an adapter, the limit for a hook. Shorter ones make the end-to-end tests quicker.
  - A refused `hello` looks like a missing broker: `connecting`, again and again. With the stub launcher, look at the broker's log first.
  - A report made while the broker is down fails after 10 s. An adapter that must not lose it reports again when it is `connected`.
  - `client/testing.ts` has helpers for waiting, sockets and child processes.

### PHASE-10, 2026-12-16

Gate on the final code: exit 0, 16 s, load average about 34 and falling (18 s at 3). `test-e2e` takes 3 to 4 s of it, beside the others. Core suite 1291 checks, broker tests 1065, client 54 tests, as before. New: 50 tests. On the final code they passed 50 times
in a row (169 s, load about 8) and 6 times with 128 busy loops on 32 processors (load 70 to 130, 19 to 24 s each).

**The launcher** (`tests/launcher.ts`) does one thing after the other, with `spawnSync` and the synchronous file functions. Node's `process.execve` replaces it with the harness, so the pid stays, and the tests compare the pid.

- **Nothing between a failure and the harness:** `launch` removes both variables first, and sets them in one place, after a success. Whatever steps 2 to 5 throw gives one line on standard error, `postal: no messaging: REASON`.
- **The start time comes from the same read as the ancestry.** `ancestors` gives a map from pid to start time, so the session's line can only be matched with a process that has one.
- **SIGKILL at the limit,** because `zmx list` may ignore SIGTERM. `spawnSync` also gives up when a child of `zmx` keeps the output open.
- **What counts as outside a repository:** only a standard error of git that starts with `fatal: not a git repository (or any`. Everything else that fails, no git included, means no messaging: a wrong worktree would put the launch in a wrong group.
- **Paths are put together as text,** as the broker does it. `path.join` changes a path with `..`.

| Case | What happens |
|---|---|
| No `ZMX_SESSION`; `POSTAL_SOCKET` set, also blank; no runtime directory | Neither variable, no message, `zmx` is not asked |
| `zmx` or `git` hangs, stops after half a line, ignores SIGTERM, is missing, fails, or is ended by a signal | Neither variable. What it printed is not used. At worst 5 s for each of the two. |
| The runtime directory or the registration cannot be written; the launch directory is a file | Neither variable, no temporary file. The launch directory stays if it was made. |
| Not in a repository | Registered with the start directory and its name |
| A bare repository; a worktree whose repository has gone | Neither variable |
| The reason cannot be written | The harness starts all the same |
| The harness's path does not exist | 127 and one line. A directory, or a script without its interpreter, aborts Node with 134. |

**The real `zmx` is out of reach:** `TestHost.startSession` is the only place that starts a launcher. Its environment is built from nothing. Before the start it fails unless `PATH` is exactly the test's own `bin`, the `zmx` there is a regular file with the content of `tests/zmx`, and both runtime
variables, if set, are below the test's directory. `bin` holds only `zmx`, `cat` and `git`, so a missing fake means "not found". Each part of the guard has a control.

**A foreign `/proc`:** `launch` takes the place of `/proc` as an argument, which only a test's own script can pass: the program has no variable and no option for it. The directory has links to the real files and a `self/status` of its own, and the same test registers when that has one number.
By hand, with bubblewrap and the fake `zmx`: in a new PID namespace it registered with a `/proc` of its own, and with the host's it did not (`NSpid: 3673776 1`).

**Controls,** each in a copy of the tree: 79 changes to the launcher and the guard, then the static checks and the recipe. All that the charter names are among them:

| Control | Caught by |
|---|---|
| Matched by name only, by pid only; only itself, or only its parent looked at | `registers only its own ancestor`, `the broker accepts its registration` |
| The harness as a child | 26 tests, by its pid |
| The directory replaced; the file in place; the file before the directory; a temporary name without a dot; a temporary file left | `keeps an existing launch directory`, `creates the directory first, then a temporary file…`, `a registration that cannot be put in place…` |
| The project from the label or the worktree; `GIT_DIR` or `GIT_WORK_TREE` used; git read in another language | `takes the project from the main repository`, `understands git in any language` |
| The launcher's own pid or start time; the stat line split at the first `)`; field 21 | `registers only its own ancestor`, `the broker accepts its registration` |
| The `NSpid` rule removed; two numbers, a missing line or an unreadable status fine | `registers nothing from a foreign /proc` |
| Either variable left; `POSTAL_SOCKET` set before the registration | `a POSTAL_SOCKET`, `an old POSTAL_RUN, and then a failure`, and others |
| A blank or an empty `POSTAL_SOCKET` as unset | `a blank POSTAL_SOCKET`, `an empty POSTAL_SOCKET` |
| No limit; SIGTERM; another default; output used after the limit; the exit code ignored | the cases with `hangs`, `the program waits 5 s…`, `a zmx list that fails` |
| An unreadable line that stops or throws; any lead; a cut-off `created` | `ignores lines it cannot read`, `does not read half a line` |
| Names, lengths, characters and modes not checked or not set, each by itself | the case that names it |
| The guard removed, and each of its four parts | `refuses any zmx but the fake…` |
| A type, lint or format error in `tests/`; a broken launcher; no test file | `typecheck`, `lint-ts`, `fmt-check`, `test-e2e FAILED` |

One more passed and is equivalent: `LC_ALL` set in the launcher's own environment does not reach the harness, whose environment is copied before.

- **bash adds `PWD`, `SHLVL` and `_`** to what it starts. `Session.launch` leaves them out, so that a test can compare the whole environment.
- **`chmod` of a directory is one more `rename` event** for who watches its parent.
- **A failed `process.execve` cannot be caught:** it aborts Node.
- **The red step:** 40 of the first 42 tests were seen to fail with "not implemented". The other two check the guard and the default settings. The cases added after the reviews met finished code, and each was seen to fail against the change that it names.
- **For PHASE-11:**
  - `new TestHost(t)`, then `startBroker()` (0.6 s, with a scratch database) and `startSession({ shell: true })`. `host.zmx(line(...))` before `session.launch()`; `line` is in `launcher.test.ts`, so move it to `testing.ts`. `launch` may be called again after `endHarness`, which is a new run in the same launch.
  - `startBroker` gives a `TestProcess` and makes a new database each time. A restart needs the database as an argument, and a way to send SIGTERM. Only `kill` (SIGKILL) and `finish` exist. After SIGKILL the next broker may find the database still locked for a moment.
  - The harness knows the lines `end` and nothing else. Reports need a command in `tests/harness.ts`.
  - The broker deletes the registration file last, after the directory. Wait for the file.
  - The broker's log is in `errors`.
  - A test process that is killed leaves its database and directory. A test that fails does not.
- **For the real launchers (IMP-001):**
  - Read the start time and the parent from one read of the stat line, after its last `)`.
  - Check `NSpid` before anything else in `/proc`. The check and the read are two lookups, as in the broker (RV-021 F-1).
  - Kill `zmx list` with SIGKILL: in a shell, `timeout -s KILL 5 zmx list`. Plain `timeout 5` waits for a program that ignores SIGTERM (tried). `timeout` also ends the children in its process group, so they cannot keep the output open.
  - The path for the socket's length limit is checked twice with a jail: on the host and inside.
  - Set both modes with `chmod`: a umask of 0777 would give a file that the broker cannot read.
  - An agent's shell must have `POSTAL_SOCKET` blank **also when its harness had none**. Otherwise a harness that a nested agent starts finds it unset, and registers over the main session's run. DEC-003 does not say this. Not tried with the real harnesses.
  - Node leaves SIGPIPE and SIGXFSZ ignored in what it starts with `execve`. A launcher in shell does not.

### PHASE-11, 2026-12-16

Gate on the final code: exit 0, 17 s three times, load average about 7 to 9. Core suite 1291 checks, broker tests 1065, client 54 tests, all as before. `tests/`: 58 tests, 8 of them new, 4 s alone and 5 s in the gate.
On the final code `just test-e2e` passed 50 times in a row (240 s, load 6 to 20) and 6 times with 128 busy loops on 32 processors (load 80 to 137, 27 to 31 s each).

**The seven cases** are the first seven tests of `tests/end-to-end.test.ts`, in other words one for each row of design section 6. An eighth covers "New run" and "An earlier run speaks late" of section 2.

| Case | What the test looks at |
|---|---|
| A broker restarts | Once after SIGTERM (exit 0), once after SIGKILL. The whole rows of two live launches before and after, also of one without a registration file. Their directories by device and inode, their sockets from inside those. A report over each socket. Two launches that ended meanwhile retire. The row of one that had retired stays the same, though its old file is back. |
| A broker starts after the harness | A second run in a directory made by the first, held open since then. The state of the same harness, a report that it made before, the row, and a report through the held directory |
| The broker down, or no socket | The time to the first state and the end of a hook: before any broker, with a broker that hangs, after a crash, and with a blank `POSTAL_SOCKET` |
| A new attachment, then the old one disconnects | The attachments in the broker's memory. Then the same adapter again, whose old connection ends late |
| An old conversation's adapter reconnects | The whole row after a broken connection and after a crash |
| A name is reused | Once with a running broker, once with a stopped one. The old directory has no links, its socket answers nobody, the old adapter never connects again. The new row has no conversation, and the old row does not change. |
| A client stalls halfway | Three silent clients, one of them after its `hello`. Others of the same and of another launch are served, PostgreSQL has no open transaction. Then the half line gets its end and its answer. |

- **Being connected cannot be seen from outside:** no message and no log line says it. `tests/broker.lisp` is loaded before the start script, keeps what `make-broker` returns, and answers the test's questions over standard input. The shipped program has no part of it.
- **Never stop a broker with SIGSTOP in a test.** It does not see the end of its input, so it outlives a test run that is killed. Four killed runs left four of them. `Broker.hang` holds the state lock inside the process instead.
- **The hook's own limit of 1 s** is too short for a test that expects its report to arrive. The tests' own hooks get 8 s.
- **A restart waits for PostgreSQL:** `startBroker` waits until the scratch database has no connection, and so no lock.

**Leftovers (VA-1).** After each control below, so after some 100 failed runs, and after a whole gate with a test made to fail: no broker, database or directory. A run killed in the middle (SIGKILL to the runner or to the test's process, SIGINT, SIGTERM): no
process is left (one child of the fake `zmx` for 20 s at most), but the directories and databases of the tests that were running are, 2 or 3 of each. Not repaired: whoever deletes them later has to know that no other run uses them. `just db-reset` drops the databases.

**Controls,** each in a copy of the final tree: 53 changes, 52 caught, seen to fail at the assertion that is about them:

| Control | Caught by |
|---|---|
| The broker deletes and makes the launch directory again, or moves it away first | `a broker restarts`, `a broker starts after the harness` |
| The stub does | `a broker starts after the harness`, and others |
| All files deleted on stop; only the socket; exit 1; a stop that retires | `a broker restarts` |
| A restart that retires live launches, forgets them, clears conversations, touches times, revives the retired; a stale socket kept; no socket opened; a missing file that retires | `a broker restarts` |
| No retirement; launches that ended under an earlier broker kept; a retired one's file kept | `a broker restarts`, `a name is reused` |
| A directory left or moved away by the retirement; connections left open | `a name is reused` |
| A detach that removes all adapters, the newest, or all of one instance; no detach; one adapter at a time | `a new attachment connects…` |
| An old run may report; a new run that keeps the conversation, is not noticed, or retires the launch; one run ID for all | `a new run starts without…` |
| A `hello` that clears the conversation; an adapter that reports again by itself when it reconnects | `an old conversation's adapter reconnects` |
| A reused name that inherits the conversation, is the old launch, or shares reports | `a name is reused` |
| Connections served one after another; a line read under the state lock or in a transaction; a stalled client dropped | `a client stalls halfway…` |
| Each socket leads to the first launch | `a broker restarts` |
| An adapter that never reconnects, gives up at once or after three attempts, or has a new instance each time; an early report that fails | five or more, among them `a broker starts after the harness` |
| A slow start; a hook with three times its limit, or none; a blank `POSTAL_SOCKET` as unset | `an adapter starts with the broker down…` |
| A launcher that registers only when a broker has run | `a broker starts after the harness` |

One more passes and is equivalent here: retirement only while the socket is open. The first check after a restart then opens the socket and the second retires. The core's tests see it.

**The brief (EX-4, VA-2):** the six rows, and nothing else. The wake timeout is in DEC-007 (30 s) and not in the design. Text that contradicts the decisions, and that no row covers, is left as it is, **for the audit:**

| `docs/brief-v0.1.md` | What contradicts it |
|---|---|
| §4: a conversation ends when "the user switches conversation"; the current one is "the one that its main session reported last"; claims are "cleared when the harness reports a new conversation" | A new run clears the conversation, and from step 4 the claims (DEC-005, design section 2). |
| §4, Wakes: "any live adapter can deliver them … prefers the one whose process started last" | Only adapters of the stored run are preferred (design section 4). |
| §8: "An adapter of a sub-agent or an old conversation sends a claim: unchanged" | DEC-008 accepts that a Claude sub-agent's claim looks like the main session's. |
| §4: "On reconnect the agent gets one hint for mail whose wake is still waiting" | A Codex session before its first prompt gets none (DEC-010). |

### Review passes and pi runs

| Run | Profile, cost | Outcome |
|---|---|---|
| PHASE-01 red (152) | implement, $0.11 | Good. One helper was tested with strings instead of characters. Repetitive process tests, rewritten by the sub-orchestrator. |
| PHASE-01 green (154) | implement, $0.05 | Correct, but wordy: rewritten at about two thirds of the length. |
| PHASE-01 judgement (155) | judgement, $0.09 | RV-010: 6 findings, one of them a real false "gone" |
| PHASE-02 red (156) | implement, $0.12 | Thorough. Listed only `*.json`, so another file would have been skipped silently. One test had a wrong `greeted` argument. Examples test rewritten by the sub-orchestrator. |
| PHASE-02 green (157) | implement, $0.06 | Correct. It left 18 checks failing and reported two wrong test helpers, rightly. Edited for length afterwards. |
| PHASE-02 judgement (158) | judgement, $0.08 | RV-011: 10 findings, mostly mutations that no test caught |
| PHASE-03 red, the check (159) | implement, $0.09 | Right cases, but about twice too long and full of copies. Rewritten by the sub-orchestrator. |
| PHASE-03 red, requests (161) | implement, $0.07 | Good. Its helper was tested with the socket open only. Shortened afterwards. |
| PHASE-03 green (163) | implement, $0.04 | Correct at the first attempt. Repeated conditions, checks that can never fail, 15 unused exports. Rewritten at two thirds of the length. |
| PHASE-03 review (165, 167) | review, $0.12 | RV-012: 9 findings. The best one: a stored process with a pid of its own could retire a live launch. The second pass covered the repairs. |
| PHASE-04 red (169) | implement, $0.13 | Right cases. Half of the tests file was an imitation of the store (`apply-fact`). Rewritten at about two thirds of the length. |
| PHASE-04 green (171) | implement, $0.09 | Correct. It used internal functions of the driver, and a failure other than an error left the connection open. Rewritten. |
| PHASE-04 judgement (172) | judgement, $0.11 | RV-013: 8 findings. The best one: no test failed when a migration's number was recorded in a second transaction. |
| PHASE-05 red (173) | implement, $0.16 | All cases, but twice too long, with a raw system call to write a name that `sh` can write. Both test files rewritten. |
| PHASE-05 green (174) | implement, $0.17 | Stopped at 60 requests without an answer. The tests passed, but a second short read would have overwritten the first, and the buffer was not pinned. Rewritten. |
| PHASE-05 review (175) | review, $0.11 | RV-014: 10 findings. The one on `errno` was plausible and wrong: SBCL saves it. The best one: `/postal` was refused as a runtime directory. |
| PHASE-06 red (176) | implement, $0.18 | All cases, but 1034 lines. It wrote `\n` in Lisp strings, which is the letter n, so 11 tests could never pass. The backlog test released the lock too early. Rewritten at under two thirds of the length. |
| PHASE-06 green (178) | implement, $0.16 | Reported those defects rightly. 397 lines. The accept thread started before its launch was registered, so one that ended at once left a launch that looked open. Two opens could overtake each other. Rewritten. |
| PHASE-06 review (182, 183) | review, $0.15 | RV-015: 13 findings in two passes, one real defect (a storage-condition while a thread starts) and two gaps in the tests. Some line numbers were wrong. |
| PHASE-07 red, part 1 (184) | implement, $0.16 | Right cases, no false start. 363 lines for half of the tests, each state built by hand. The second half was not delegated. Both halves written by the sub-orchestrator in 600 lines. |
| PHASE-07 green (186) | implement, $0.10 | Its tests passed, but it listed the live launches **without the state lock**, which no test noticed. One function of 100 lines. It treated the unknown effects as done. Rewritten; a test now sees the lock. |
| PHASE-07 review (187, 188) | review, $0.21 | RV-016. The first pass found no way to retire a live launch, and four wrong implementations that the tests accepted, all real. The second pass covered the repairs and found two more gaps in the tests. 16 findings in all. |
| PHASE-12 red (189) | implement, $0.09 | Right cases at the first attempt, in 229 lines. One wrong count of log lines. The interleavings were written by the sub-orchestrator; all made shorter. |
| PHASE-12 green (191) | implement, $0.15 | Correct, and it found two wrong tests, rightly. Wordy: conditions handled in three places, two helpers used once. A failed detach was kept only for two kinds of exit. Rewritten. |
| PHASE-12 review (192) | review, $0.14 | RV-017, first pass: 7 findings, no defect in the code. The best one: a detach that succeeded could be kept for ever. |
| PHASE-12 judgement (193) | judgement, $0.12 | RV-017, second pass, after the repairs: 5 findings. The best one: no test saw the list of failed detaches change without the lock. |
| Repairs of RV-018, review (194) | review, $0.07 | RV-019: 5 findings, all minor, no defect in the code. The best ones: two of the new criteria for PHASE-08 could not have failed for a plausible wrong stop or answer. |
| PHASE-08 red (196) | implement, $0.21 | Stopped at 60 requests without an answer. Right cases and good names. It wrote `\n` in a Lisp string again, removed blank lines to meet a limit on length, and gave a 60 s interval to a test that needs a check. Rewritten. |
| PHASE-08 review (198) | review, $0.22 | RV-020, first pass: 10 findings, no defect that loses work. The best one: two threads could write to the log at once, and one could block. |
| PHASE-08 judgement (199) | judgement, $0.19 | RV-020, first pass: 12 findings, mostly wrong implementations that the tests accepted, nearly all real. The best ones: the start script was never what loaded the broker, and the count of unfinished changes could have been a flag. |
| PHASE-08 review (201) | review, $0.17 | RV-020, second pass, over the repairs: 5 findings, no defect in the code. It found the cause of the test that failed by chance by reading, as the runs had shown it. |
| Repair of RV-018 F-1 and the gate, probes (202, and one at the end) | read, under $0.01 each | The namespace test passes in pi's sandbox. |
| The same, review (204) | review, $0.13 | RV-021: 9 findings, no path to a false "gone" but two lookups in a row. The best one: a rule that looked at pid 1 only passed the tests. |
| PHASE-09 red, pure modules (207) | implement, $0.05 | Good, nearly unchanged. It tested the line splitter with plain arrays only, where `slice` copies. |
| PHASE-09 red, connection and hook (208) | implement, $0.17 | Right cases, but 1330 lines, with time limits that a busy machine would break. Its test of the failed write connected to another broker. Rewritten in about 900. |
| PHASE-09 green, pure modules (210) | implement, $0.02 | Correct for the tests, but kept parts were not copied when they came as a `Buffer`. Shortened. |
| PHASE-09 green, connection and hook (212) | implement, $0.08 | Correct, also the delayed `destroy`, but 425 lines with much repeated state. Rewritten at under two thirds of the length. |
| PHASE-09 review (215) | review, $0.19 | RV-022, first pass: 5 findings, 3 real defects in the code, each proven by a script: a pending write, a path like a port, the first `onState`. The best review so far. |
| PHASE-09 judgement (216) | judgement, $0.13 | RV-022, first pass: 12 findings, mostly wrong implementations that the tests accepted, nearly all real. |
| PHASE-09 review (217) | review, $0.17 | RV-022, second pass: the repair of the pending write had broken bursts of reports. 3 findings, all real. |
| PHASE-10 red (218) | implement, $0.30 | Stopped at 60 requests without an answer, while shortening. All cases, but 660 lines for the tests alone, a start time read from a process that had ended, and several checks in one test. Rewritten as a table of failures and a host for the tests. |
| PHASE-10 review (221) | review, $0.17 | RV-023, first pass: 11 findings. The best one: `path.join` gave other paths than the broker's, which also showed that slashes of `XDG_RUNTIME_DIR` were kept. |
| PHASE-10 judgement (222) | judgement, $0.09 | RV-023, first pass: 12 wrong launchers that the tests accepted, all tried. Ten of them became tests. |
| PHASE-10 review (224) | review, $0.19 | RV-023, second pass: 5 findings, all real. Two tests could fail by chance, which 50 runs had not shown. |
| PHASE-10 launcher (Claude Sonnet) | about 100k tokens | Correct at the first attempt: afterwards only checks became stricter (paths, git's message, the stat line, the harness's path). It found that bash adds variables, rightly, and left the tests alone. |
| PHASE-11 red (225) | implement, $0.26 | Stopped at 60 requests without an answer, while shortening. All eight cases, right in substance. An old adapter that had reported nothing itself, results that nobody checked, and six helper classes. Rewritten, with a relay in place of two of them. |
| PHASE-11 judgement (227) | judgement, $0.15 | RV-024, first pass: every half sentence of the table has an assertion. 12 wrong versions that pass, each caught by another suite. |
| PHASE-11 review (228) | review, $0.20 | RV-024, first pass: 5 findings. The best one: a test that a busy machine could cancel. |
| PHASE-11 brief (229) | judgement, $0.06 | The best one for its price: DEC-007 settles the wake timeout, which the sub-orchestrator had called open. Found the texts that still contradict a decision. |
| PHASE-11 review (230) | review, $0.17 | RV-024, second pass: 4 findings. One child of the fake `zmx` could outlive a killed run. |

## Autonomy log

One line for each decision: phase, what, why, tier (decided, deferred or escalated).

- PHASE-01: UUIDs are accepted in lower case only. PostgreSQL returns lower case, and one run or boot must never look like two. Decided.
- PHASE-01: "letters" and "digits" mean ASCII. Any digits are accepted for the pid and the time, leading zeros included, and an ID prints as the text that was parsed. Decided.
- PHASE-01: `pid_namespace` and `start_ticks` go from 0 to 2^63-1, because the design stores them as bigint. Decided.
- PHASE-01: control characters are Unicode's category Cc, which includes 127 to 159. Decided.
- PHASE-01: an empty `project` is accepted: the design gives only an upper limit, and `/` outside a repository has an empty name. Decided.
- PHASE-01: a number with an exponent of four digits or more makes the text unreadable, before jzon sees it. The design already refuses `1e400`. Decided.
- PHASE-01: `core/json` and `core/fields` are added to the design's core modules, so that registrations and the protocol share one reader and one set of rules. Decided.
- PHASE-02: the `value` that answers `report-conversation` is `{}`. The design shows a result and no content. Decided.
- PHASE-02: when several rules of the broker's table apply, the order is: `bad-json`, `hello-required`, second `hello`, `unsupported-version`, a bad `type`, `unknown-type`, bad fields. The table gives no order. Decided.
- PHASE-02: a version that is not an integer, also `1.0`, is `bad-message`. Another integer is `unsupported-version`, whatever the other fields. Decided.
- PHASE-02: `conversation` and `project` count characters as Unicode code points. Decided.
- PHASE-02: an example's directory gives its kind and, for an invalid request, its code. The file is the raw message, so that it can also hold text that is not JSON. Decided.
- PHASE-02: the sub-orchestrator wrote the examples from a script instead of a Sonnet worker: the brief would have been as long as the files. Decided.
- PHASE-02: a long run of digits makes jzon slow (300,000 digits took 3 s), so a 1 MiB line can keep one connection's thread busy for a while. Not limited: the design names no such limit, and no lock is held while a line is parsed. Reported to the seat.
- PHASE-03: nothing stored, process unknown, good file: no row of the check table names this case. Nothing happens, because the design says that unknown changes nothing. Decided.
- PHASE-03: facts and effects are lists, a name and then a plist or arguments. `equal` compares them whole, and the log and a later journal can take them as they are. Decided.
- PHASE-03: the state's row holds only what a decision depends on: the process without its pid, the run, the conversation and whether it has retired. The pid always comes from the launch ID, so the two cannot differ. Decided.
- PHASE-03: a check that retires a launch leaves the memory as it is. The connections detach as they close, as the design says. Decided.
- PHASE-03: a request for a launch that is not stored signals an error, which the broker answers with `internal`. No row covers it, and it cannot happen: a socket opens only after the row is stored. Decided.
- PHASE-03: `:gone` without evidence, or evidence without `:gone`, is an error of the caller. Decided.
- PHASE-03: a retired launch whose socket failed to close gets no second attempt from `decide`. The table in the locked design asks only for the deletion. Deferred to PHASE-07, reported to the seat.
- Seat, after charter A: both points on jzon are settled. The exponent guard stands, because the design already makes `1e400` `bad-json`. Slow digit
  runs are accepted: they hold one thread and no lock. PHASE-06 and PHASE-08 must not let closing or stopping wait for a thread that is parsing. Decided.
- Seat, after charter A: `core/process` read by hand against the design's retirement table. Six rows, same order, three that return `:gone`.
- Seat, after charter B: `core/decide` read by hand against both tables of design section 4. One clause gives `launch-retired`, and only for `:gone`.
- Seat, after charter B: RV-012 F-7 (a close that fails after the retirement is committed) needs no change to the design's table. PHASE-06 makes closing a
  launch's socket total: whatever a system call answers, the server forgets the socket and wakes its threads, and reports a problem without
  signalling. PHASE-07 tests that the files are still deleted after a failed close. Decided.
- PHASE-04: a store is the Postmodern connection itself, without a struct around it. `open-store` connects, locks and migrates, so that the order is in one place. Decided.
- PHASE-04: the three facts that change a row signal an error when the launch has no row or has retired, instead of changing nothing. Decided.
- PHASE-04: `schema_migrations` holds the number only. A badly named `.sql` file and two files with one number are errors. A missing migration with a lower number than a recorded one is applied. The design does not name these cases. Decided.
- PHASE-04: the connection goes over a Unix socket only. PHASE-08 reads the `PG*` variables and can add more if it needs to. Decided.
- PHASE-05: the socket is deleted with `unlinkat` in the launch's directory, opened without following a link. With a plain path, a link in place of that directory would lead to another launch's socket. Decided.
- PHASE-05: a launch's directory that is itself a link is not deleted, and its registration stays. The problem is reported like an occupied directory. Decided.
- PHASE-05: `/proc/PID/stat` is decoded as Latin-1, so a name in any octets is read. `conclude` is unchanged. Decided.
- PHASE-05: a pid outside 1 to 2^31-1 gives `:failed` without a call, so such a launch stays unknown. Decided.
- PHASE-05: `launch-directory` and `*socket-name*` are added to `core/launch-id`, so that the paths of a launch have one source. Decided.
- PHASE-05: only directories that the broker creates get mode 0700; an existing one keeps its mode. Decided.
- PHASE-05: a file name that is not valid UTF-8 is a bad file without its name and time. Decided.
- PHASE-04 and 05: the sub-orchestrator rewrote the workers' tests and code for length after each run, and the negative controls ran on the rewritten code. Decided.
- Seat, after charter C: `processes` and `runtime-files` read by hand. Only ESRCH gives `:no-process`. Deletion names three things, follows no link, and
  ends at the first failure, so the registration goes last.
- Seat, after charter C: the store has no function that lists the live launches. The check needs one, so PHASE-07 adds it. Decided.
- PHASE-06: the handler gets a connection and asks for lines, instead of being called for each line. So what belongs to a connection can live in the handler, and its end is in one place. Decided.
- PHASE-06: `socket-server` itself sends `hello-required` when no line arrives in time, `too-long` and `too-many-connections`, because only it sees these cases. It closes after an answer by the core's `closes-connection-p`. Decided.
- PHASE-06: opening and closing return NIL or the reason, like `delete-launch-files`. A second open changes nothing, and closing a launch that is not open does nothing. Decided.
- PHASE-06: the time for the first line runs from the accept until the line is complete. The time for an answer covers the whole answer. The stricter readings. After the first line, a `hello` that was refused as `bad-message` starts no new limit. Decided.
- PHASE-06: 1 MiB is the line without its newline, so the buffer may hold 1 MiB and one octet. Decided.
- PHASE-06: an error of `accept`, too many open files included, closes the launch's socket and its connections. The next check opens it again. Decided.
- PHASE-06: a client whose line is too long may see a reset connection after it has read `too-long`, because octets that it sent are left unread. The same for `too-many-connections`. The broker does not read them away: the design says answer, then close. PHASE-09 must read the answer before it gives up on a failed write. Decided.
- PHASE-06: the sub-orchestrator rewrote the workers' tests and code for length and for the races above. The controls, both series of runs and the review used the rewritten code. Decided.
- Seat, after charter D: `socket-server` read by hand. One owner closes each descriptor, other threads only shut down registered sockets, and nothing
  under its lock waits for a client. An accept thread that dies closes its own launch, so "only the check closes sockets" has this one exception. It is
  safe: the next check opens the socket again. Decided.
- PHASE-07: facts are logged under the state lock, after the commit and the new memory. So the lines keep the order of the facts. A log that fails is ignored. Decided.
- PHASE-07: a connection counts as lost when it no longer answers `select 1`, asked after each failed change. The kind of the condition does not decide, because Postmodern signals several. A connection stuck in a failed transaction counts as lost too. Decided.
- PHASE-07: when the registrations cannot be listed, the live launches are checked all the same, and one whose own process has gone retires. The design lets the stored row decide ("the stored facts are enough"). Decided, reported to the seat.
- PHASE-07: the problems that a check finds replace those of the last check, and only new ones are logged. So one is forgotten as soon as a check does not find it, and nothing grows. After a check that could not read a file for another reason, its old problem may be logged once more. Decided.
- PHASE-07: a problem of a launch is known by its kind and the launch, not by its text. Another reason for the same failed effect is not logged again. Decided.
- PHASE-07: a file that names another process than the stored one is a bad file, by path, inode and time like the others. Decided.
- PHASE-07: control characters in a log line become spaces, so that a file's name cannot make a line of its own. Decided.
- PHASE-07: `process-identity-pid` and `control-character-p` are exported from the core. `just test-only NAME...` runs single broker tests. Decided.
- PHASE-07: a launch that retires without a registration file and with an occupied directory is never tried again. The design's two lists do not cover it. Deferred, reported to the seat.
- PHASE-07: the sub-orchestrator wrote the second half of the tests, and rewrote the workers' tests and code. The controls, the runs and the review used that code. Decided.
- Seat, after charter E: `broker.lisp` read by hand. The steps have the design's order, one clause retires, and the conclusion is about the process that
  `process-to-check` names, observed in the same call.
- Seat, after charter E: when the registrations cannot be listed, a live launch whose own process has ended still retires. The evidence is the process and
  the stored row, not the listing. Decided.
- Seat, after charter E: a directory that outlives a launch without a registration file is accepted. It is empty of meaning, and a reboot clears it. Decided.
- PHASE-12: a connection that was answered `internal` stays open, as the table says, and a `hello` answered so was not accepted. Decided.
- PHASE-12: when the launch's sockets are closed before the answer `retired` is written, the client sees only the end. The request has attached and changed nothing. Decided.
- PHASE-12: an effect that fails after the commit, such as an answer, is logged and ends the connection, because a part of the line may have been sent. Decided.
- PHASE-12: every connection detaches through the path, also a hook's, so that no rule about who attaches stands outside the core. It costs one query for each connection. Decided.
- PHASE-12: a detach that fails is kept and repeated by each check until it succeeds. The design does not name the case. Decided.
- PHASE-12: `make-broker` has no handler argument any more, and hands its limits to `make-socket-server`. Decided.
- PHASE-12: the shared test helpers are in `test-threads.lisp`, `test-clients.lisp` and `test-broker.lisp`. The current connection in `with-broker` is an observer. Decided.
- PHASE-12: controls run in copies of the tree, several at once, instead of in the repository. Decided.
- PHASE-12: the sub-orchestrator wrote the tests of the interleavings and rewrote the worker's code. The runs, the controls and the review used that code. Decided.
- Seat, after charter F: the request path in `broker.lisp` read by hand. Nothing in the core, the process check, the file code or the store changed, so
  what counts as gone is the same. RV-017 was concluded while its last 50 runs were still going. They ended without a failure, on the committed files (same checksum).
- Seat, after charter F: the gate took 38 s against its budget of 30 s, with a load average of about 60 from other work on the machine. It took 15 s
  on a quieter one. The budget stays; PHASE-11 measures again. Decided.
- Seat, Codex checkpoint (RV-018, `gpt-6.2-sol`, high; source read only, nothing run): 7 findings, no ordinary race between requests and retirement.
  F-2 (a lost reply to COMMIT is answered `internal`) and F-3 (a condition that fails to print) are repaired before PHASE-08. F-7 and the interleavings without a test become criteria of
  PHASE-08. F-4, F-5 and F-6 are tolerated, with reasons in the ledger. Decided.
- Seat, RV-018 F-1: a broker in a PID namespace that still has its parent's `/proc` would retire live launches. A probe with `unshare` showed it: signal 0
  reached our own process 2, and `/proc/2/stat` described `kthreadd`. `NSpid` in `/proc/self/status` had two numbers there, and one with a `/proc` of its own.
  A repair changes what counts as gone, so the user decides. Escalated.
- Seat, after charter F2: the repairs of RV-018 F-2 and F-3 and the new criteria of PHASE-08 (EX-6, VT-4 to VT-6) read by hand. The seat's own gate: exit 0,
  16 s. PHASE-08 starts while F-1 waits for the user, because its repair is only in `processes.lisp`. Codex verifies its findings once, after F-1 is settled. Decided.
- User, 2026-12-16: approved the repair of RV-018 F-1. When `/proc` belongs to another PID namespace than the broker's own, the process check concludes unknown
  and not gone. It is made after PHASE-08, because one charter writes at a time.
- Seat, after charter G: `main.lisp` and the changes to `broker.lisp` read by hand: start order, stop, exit codes. Nothing there deletes a file or retires a launch.
  The seat's own gate: exit 0, 29 s. PHASE-08's own tests had no red step; its 49 controls are the evidence that they can fail. Accepted. Decided.
- Seat, after charter G: a database that hangs without being lost holds the check and the stop without a limit. The design names no limit, so none is added. For the audit. Deferred.
- Seat, after charter G: the gate is at its budget. The next charter lowers its time, without fewer checks, before PHASE-09 to 11 add theirs. Decided.
- Seat, after charter G2: the repair of RV-018 F-1 read by hand. It only adds a reason to count the stat as unreadable; `conclude` and `decide-check` did not change.
  The seat's own gate: exit 0, 16 s. RV-021 F-1 (the `/proc` mount changes between two reads, microseconds apart) stays tolerated: one more line can close it later. Decided.
- Seat, after charter G2: the launcher has the same trap, so PHASE-10 gets EX-6 and VT-6. They follow from the user's approval and from step 6 of the launcher's rules. Decided.
- Seat, RV-018 closed: Codex verified all its findings. A new one, F-8, is tolerated: another process that shares the broker's standard error could fill the pipe between
  `write-log`'s check and its write, and block the broker until somebody reads. No committed change is lost. The ledger names a repair in one place. For the audit to weigh. Deferred.
- Seat, after charter H: `connection.ts`, `report.ts` and `main-session.ts` read by hand. The seat's own gate: exit 0, 17 s. The client's limit of 300 ms for lines that the
  broker does not take is a time that the design does not name. It stays inside the client and protects the harness, so it stands. Step 4's longer messages need another look at it. Decided.
- Seat, after charter H: an exception from a caller's own `onState` is not caught. It is the caller's error, and hiding it would help nobody. Decided.
- Seat, after charter I: `launcher.ts` and the guard in `testing.ts` read by hand. The six steps are in order, the identity is that of the session's process, and a launcher
  in a test reaches only its own `bin`. The seat's own gate: exit 0, 17 s. The 5 s for `git` stand, because step 6 lets any step time out. The design should name them. For the audit. Decided.
- Seat, after charter I: an agent's shell should blank `POSTAL_SOCKET` also when its harness had none, or a harness that it starts could register over the main session's run. DEC-003 does
  not say so, and it is the user's decision. Reasoned, not tried. For the user, before IMP-001. Deferred.
- Seat, after charter J: the brief's changes compared with the design's table, row by row: nothing else in it changed. The seat's own gate on d5a5523: exit 0, 17 s. RV-010 to
  RV-024 are closed. `design.md` and `flake.nix` did not change during the run. All twelve phases are done, and the seat stops here. Next: `/audit SL-003`. Decided.
- User, 2026-12-16: yes, an agent's shell blanks `POSTAL_SOCKET` even when its own harness had no socket. Recorded in DEC-003. This settles the two deferred lines on it (seat after charter I, and PHASE-10).
- User, 2026-12-16: the four places in the brief that contradict decisions (table at the end of "PHASE-11") are to be decided in the audit.

- RV-018 F-2: a request also ends without an answer when the store was lost before the COMMIT. The broker cannot tell the two apart, and the client sends it again in both cases. Decided.
- RV-018 F-2: the table of errors in design section 3 says that a failed query answers `internal`. It now holds only while the store works. The design is locked, so the text is left for the audit. Deferred.
- RV-018 F-3: the helper has a module of its own, `broker/condition-text.lisp`, because `socket-server`, `runtime-files` and `broker` all need it and none of them owns it. Decided.
- PHASE-08: VT-4 also names checks, detaches and a client that does not read, and VT-5 says that the client sees the end and no result (RV-019 F-4, F-5). The new criteria have `[[proof]]` entries in the commitment ledger. Decided.
- RV-018 repairs: written by the sub-orchestrator, because a brief would have cost more than the change. pi did the review. Decided.
- PHASE-08: the main thread does the checks. The design gives the check one thread, and this is it. So no second thread has to watch for its end, and it ends before the sockets close. Decided.
- PHASE-08: SIGTERM before the first check ends the process at once, with exit 0. Nothing has begun then that PostgreSQL does not undo. Decided.
- PHASE-08: SIGINT stops the broker like SIGTERM, because Control-C would unwind the main thread between a commit and its effects. Decided.
- PHASE-08: a check that fails gives exit 1, also during a stop. Decided.
- PHASE-08: a request that the stop refuses ends its connection without an answer, like a lost store. The design names no code for it, and the client sends it again. Decided.
- PHASE-08: the change in progress is waited for without a limit, as the design says. The supervisor has the last word. Decided.
- PHASE-08: the log never waits. A line that cannot be written at once is lost, and one over 4095 octets is cut. Facts are in the database; only the evidence of a retirement is in the log alone. Decided.
- PHASE-08: `PGHOST`, `PGUSER` and `PGDATABASE` have no default, so that a broker never finds a database that nobody named. Decided.
- PHASE-08: `just run DIRECTORY [DATABASE]` starts a broker by hand. The directory is an argument that must be given, so the recipe never reaches the user's real one. Decided.
- PHASE-08: the sub-orchestrator wrote the code and the in-process tests, and rewrote the worker's process tests, because the design of the stop was in its head and the brief would have been longer than the code. pi wrote the first process tests and did the reviews. Decided.
- PHASE-08: a test of PHASE-12 that failed by chance is repaired here. Decided.
- PHASE-08: the gate is at the edge of its budget. Faster starts for tests are left to PHASE-10 and 11, which need them most. Deferred, reported to the seat.
- RV-018 F-1: the rule on text is in the core, beside `stat-start-ticks`. The read is in `processes.lisp`. Decided.
- RV-018 F-1: the test needs unprivileged user namespaces. Where they are forbidden it fails and does not skip. Decided.
- RV-018 F-1: the two lookups of `/proc` are not made one (RV-021 F-1). Tolerated, reported to the seat.
- RV-018 F-1: the row "missing or cannot be read" in the design's table now also covers a foreign `/proc`. The design is locked, so the text is left for the audit. Deferred.
- The gate: the parts run side by side with `just`'s own `[parallel]`, and the tests that start the broker are a second suite. A saved image was not needed, so none can be out of date. Decided.
- The gate: a part that passed shows only the last lines of its output. Decided.
- The repair and the gate were written by the sub-orchestrator, because a brief would have cost more than the change. pi did the review. Decided.
- PHASE-09: a refused `hello`, whatever the code, ends the connection, and the next attempt comes after the usual 500 ms, until `close`. The design treats every error alike, and a broker can be upgraded. `retired` too: its socket is gone soon, and an attempt costs little. Decided.
- PHASE-09: each `hello` has a new ID, because it is a new request for each connection. `instance` and `started` stay. Decided.
- PHASE-09: a `hello` without an answer fails after the same 10 s as any request, and the connection is made again. Decided.
- PHASE-09: an error answer fails the report at once, `internal` included. The caller may try again. Decided.
- PHASE-09: without a socket path or run, a report fails at once instead of after 10 s. Decided.
- PHASE-09: the client checks the length and the characters of a conversation itself, because one that is too long for a line would cost the connection each time. Decided.
- PHASE-09: a message that breaks the protocol, or a line over 1 MiB, ends the connection. The design names that limit for the broker; the client uses the same against a server that never ends its line. Nothing new goes over the wire. Decided.
- PHASE-09: the times are a second, optional parameter, so the first one has exactly the design's fields. `HookEvent` is `unknown`, because a hook passes what it parsed. Decided.
- PHASE-09: `agent_id` null counts as no `agent_id`. Any other value, also an empty text, means a sub-agent. Decided.
- PHASE-09: the first state is reported just after `connectAdapter` returns, so that the callback can use the adapter. An exception that the caller's `onState` throws is the caller's. Decided.
- PHASE-09: lines that the broker leaves unread for 300 ms end the connection, because they would keep the harness alive. Later steps with long messages must look at this limit again. Decided.
- PHASE-09: `close` fails the waiting reports at once and does not wait for the broker. Decided.
- PHASE-09: no test with the real broker in the gate: PHASE-11 has them. Done by hand once. Decided.
- PHASE-09: the sub-orchestrator rewrote the workers' tests and code. The runs, the controls and the reviews used that code. Decided.
- PHASE-10: `git` gets the same limit as `zmx list`, 5 s, and the same end. The design names the limit for `zmx list` only, but also says that a step may time out. Decided, reported to the seat.
- PHASE-10: no git, a git that fails and a repository without a worktree mean no messaging. The design has a rule only for "outside a repository". Decided.
- PHASE-10: the launcher writes one line on standard error when a step fails, and none when step 1 says that there is nothing to do. Decided.
- PHASE-10: the registration file gets mode 0600. The design shows none. Decided.
- PHASE-10: the limit and the place of `/proc` are arguments of a function and not of the program. Decided.
- PHASE-10: Sonnet wrote the launcher, because real ones will be modelled on it. The sub-orchestrator rewrote the worker's tests. Decided.
- PHASE-10: whether agents' shells blank `POSTAL_SOCKET` when their harness had none: left to IMP-001. Deferred, reported to the seat.
- PHASE-11: an eighth test covers a new run and a late report of the earlier one, because the charter's controls name them and no row of the table does. Decided.
- PHASE-11: the attachments are read from the broker's memory by a file that only the tests load. Nothing of it is in the shipped program. Decided.
- PHASE-11: the limit for one test of `test-e2e` is 60 s instead of 20 s. Each wait keeps its own limit of 8 s. Decided.
- PHASE-11: `test-e2e` compiles first, because its brokers start side by side and would write the same compiled files. Decided.
- PHASE-11: a killed test run leaves its directories and databases, but no process (RV-023 F-6, RV-024 F-1). Tolerated, reported to the seat.
- PHASE-11: the answer on the wake timeout comes from DEC-007, because the design does not give it. Decided.
- PHASE-11: the real launchers stand in step 3 of the brief's build order, as "between steps 3 and 4", so that the numbers that other texts use stay. Decided.
- PHASE-11: four places in the brief contradict a decision, and no row of the design's table covers them (list above). Not edited. Deferred to the audit.
- PHASE-11: the sub-orchestrator rewrote the worker's tests. The runs, the controls and the reviews used that code. Decided.

## Harvest
<!-- single-copy: updated in place each harvest; ids only, never restated content -->
fresh-as-of: 2026-12-17 · audit concluded, RV-025; reconcile is next · on top of 5e25239

### Produced
- Scope `slice-003.md`. Research round `research/research.md` (local).
- DEC-005 to DEC-012. IMP-001. `design.md`, RV-007. `plan.toml`, `plan.md`, `commitment-ledger.toml`, RV-008, RV-009.
- Code: `broker/`, `client/`, `protocol/examples/`, `tests/`. Use: `docs/development.md`. Reviews: RV-010 to RV-024. Audit: RV-025.
- CHR-007 (the broker as a user service) and CHR-008 (pi's conversation ID on a tool call), from the audit.

### Learned
- In the research file, in the sections above on the design run and on misuse of the files, and under each phase in "Implementation run".
- For the real launchers: "PHASE-10".

### Open
- The changes to `design.md` and the selectors: "Reconciliation Brief" in RV-025.
- CHR-007 and CHR-008, for step 4.
- The line format of `zmx list` comes from the research notes. The stub launcher's parser never met the real output. Check it before IMP-001.
- IMP-001 (real launchers), before step 4. CHR-005 (database role), for step 4. CHR-006 (logout), the user's.
