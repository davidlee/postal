# SL-008: draft decision revisions from RV-041

Status: **applied 2026-12-22** (human approved): R1, R2, R3, R6, R7 edited into DEC-049, DEC-056, DEC-059, DEC-048, DEC-051; R4 = DEC-061, R5 = DEC-062. Kept as the change record. The
human choices quoted are from 2026-12-22, answering RV-041.

| Draft | Acts on | RV-041 finding |
|---|---|---|
| R1 Bind roles, not names | revises DEC-049 | F-1 |
| R2 doctrine-rv mapping by `awaiting` | revises DEC-056 | F-2, F-5 |
| R3 Dropped ball: unseen vs working | revises DEC-059 | F-4 |
| R4 A gone party ends the rally; restart re-asks | new | F-3 |
| R5 Reference grammar; referees read only | new | F-5 |
| R6 Referee runs: own thread, captured output | amends DEC-048 | F-6 |
| R7 Turn-notice words are self-sufficient | amends DEC-051 | F-9 |

Not decisions (go to design.md or the scope): F-7 (stale framing in DEC-045 and
the scope's Risks), F-8 (state transition table, inq-24, verification and clock).

---

## R1 A rally with a referee binds the referee's role labels to its two parties at open (revises DEC-049)

**Context.** DEC-049 binds by mapping the referee's party names to live launch
names. Doctrine's raiser and responder are free-text labels, by default the
literal words `raiser` and `responder` (`~/dev/doctrine/src/review/verbs.rs:132-137`).
Binding by name refuses every default ledger, and checks only that an agent typed
names right.

**Choice.** `rally-open` with a referee carries the two role labels:
`{with, referee, ref, mine, theirs}`, where `mine` is the opener's label and
`theirs` the other party's (for doctrine-rv: `raiser` / `responder`, or the
ledger's own labels). The synchronous checks of DEC-049 stay, plus: both labels
match the label grammar (R5) and differ. The answer is `{rally, state: binding}`.
The broker then asks the referee:

- its `parties` equal the two labels as a set → open; the turn label maps to a
  launch through the stored binding; the holder gets a turn notice;
- `over: true` → refused, reason `already-over`;
- labels differ → refused, reason `roles-differ`;
- a fault → DEC-053 (counts toward the three).

After binding, every answer is read through the stored binding; `parties` that
differ from it is a fault (DEC-053, unchanged).

**Alternatives.** Keep name binding and tell agents to create ledgers with
`--raiser`/`--responder` set to launch names: fragile; depends on ISS-004 never
recurring. Broker infers roles from who acts first: needs doctrine events postal
does not see.

**Consequences.**
- Scope item 6 is reworded: the broker binds the referee's labels, not names.
- ISS-004 no longer affects rallies; the `concerns ISS-004` relation stays as history.
- Rally rows store the label → launch map.
- An opener that swaps the labels gets a rally where each party is woken for the
  other's work; the turn notice names the role (R7), so the agent can see it and close.

## R2 doctrine-rv maps `awaiting` alone, reads the ledger through `--`, and refuses any other reference shape (revises DEC-056)

**Context.** `awaiting` is doctrine's priority summary: responder if any finding
is open or contested, else raiser while not concluded, else none
(`derive.rs:43-66`). `concluded` can be true while findings are open, and
`awaiting: none` occurs only when concluded with nothing outstanding. DEC-056
did not say which field wins, and its "none and not concluded" branch can never
occur. The human chose: open findings win.

**Choice.** `referee/doctrine-rv.ts` (packaging as DEC-056):

1. Refuse a reference not matching `^RV-[0-9]+$` (exit non-zero: a fault).
2. Run `doctrine show --json -- <ref>` (verified 2026-12-22: `--` after the flags works).
3. Map `.review.awaiting`: `responder` → `{turn: <responder label>, over: false}`;
   `raiser` → `{turn: <raiser label>, over: false}`; `none` → `{turn: null, over: true}`.
   Any other value, or a missing field → exit non-zero.
4. `parties` is always `[<raiser label>, <responder label>]`.

The referee contract narrows: `turn` is null only when `over` is true.

**Consequences.**
- `concluded` is not read; the rally ends when doctrine reports nothing outstanding.
- Accepted (human, 2026-12-22): the turn passes to the responder on the raiser's
  first finding, so the responder starts mid-pass and turns pass more often. DEC-044
  stays at 20 round trips. Debouncing the handoff (wait for a stable answer, or
  for the old holder to stop) is the expected tuning; decide it from the real
  run's behaviour, not in advance.
- IMP-538 must cover the meaning of `awaiting`, not only its name.
- Fixtures add: concluded with open findings; awaiting none.

## R3 A dropped ball is an unseen notice after 5 minutes, or a started turn silent for 30 minutes (revises DEC-059, condition b)

**Context.** DEC-059 (b) called a holder silent for 5 minutes a dropped ball. A
holder fixing findings and running tests is silent that long while working, so
it would be nudged twice and then reported stalled.

**Choice.** The ball is dropped when the referee's turn stays with holder H and:

- (a) unchanged: stop-check allowed H's stop while H held the turn, or the hook failed;
- (b) H's turn notice is unseen 5 min after delivery (no turn start since);
- (c) H started a turn after the notice, and nothing from H (rally mail,
  report-turn, stop-check) for 30 min.

Nudges, their limit (2 per hold, 5 min apart), stalled and paused are unchanged.
5 and 30 min are first values, one constant each.

**Consequences.**
- The broker uses H's last turn start (report-turn) and the notice's `seen`, both stored.
- A hook failure during a long turn is found after 30 min, not 5.

## R4 A rally ends as party-gone when either party's launch retires; after a broker restart every live rally is asked again (new)

**Context.** No decision covers a party that retires mid-rally, or a broker restart
with referee runs in flight (RV-041 F-3). The human chose: end the rally.

**Choice.**
- When a launch retires, each of its rallies that is binding, open, paused or
  stalled ends with reason `party-gone`. The other party gets the quiet end
  notice of DEC-052; status and tail show it.
- Referee runs, `pending` and the again-flag are in memory only. At broker start,
  each binding or open rally is marked to be asked, as rally activity (DEC-048),
  so a binding rally completes and stale turns are refreshed. Until that run ends,
  stop-check answers `pending: true` (the hook's 3 s deadline still bounds it).
- Nudge and dropped-ball timers are computed from stored times, so they survive restarts.

**Consequences.** End reasons: closed, stopped, over, limit, faulted, refused,
party-gone.

## R5 The broker checks a referee reference and role labels against a fixed grammar; a referee must only read (new)

**Context.** The referee runs as the broker, outside any jail, in a worktree that
jailed parties can write, with a reference an agent chose. Passing arguments
without a shell stops shell injection, but not option injection (`--foo`). The
human chose: jailed pairs may open rallies with a referee, with validation.

**Choice.**
- A reference is 1–64 characters of `[A-Za-z0-9._:-]`, starting with a letter or
  digit. Role labels are 1–64 characters of `[a-z0-9._-]`, starting with a letter
  or digit. `rally-open` refuses anything else (`bad-message`).
- The command runs with exactly its path and the reference (DEC-054, unchanged).
  The broker gives it no environment from the parties.
- A referee must only read the worktree and run no program taken from it.
  `docs/` says so where referees are registered. doctrine-rv meets it: `doctrine show`
  starts no child process (`strace -f -e execve`, 2026-12-22).
- RSK-001 records: rallies with a referee let jailed parties pick what the unjailed
  referee reads; bounded by the grammar and the read-only requirement.

**Consequences.** Protocol examples for each refusal. RSK-001 amended.

## R6 Each referee run has its own thread and captures at most 64 KiB of output (amends DEC-048)

**Context.** The notifier runs one program at a time on one thread, discarding
output and with no working directory (`broker/notifier.lisp:111-113`). If all
referee runs shared one thread, one slow referee (10 s, DEC-053) would push other
rallies' stop-checks past their 3 s deadline (DEC-058).

**Choice.** Extract from `notifier.lisp` the start / wait-with-deadline / kill
process group / reap routine, parameterised by working directory and output
handling. The notifier keeps its queue and thread. Each referee run gets its own
thread (DEC-048 already allows at most one per rally), runs in the rally's
worktree (DEC-055), and captures stdout up to 64 KiB; more is a fault (DEC-053).
Stderr is handled as DEC-053 says.

**Consequences.** One process routine, two callers. 64 KiB is a first value.

## R7 Turn-notice and nudge words carry everything needed to act after a context loss (amends DEC-051)

**Context.** After `/clear` or compaction, a session no longer knows it is in a
rally; the notice is all it has.

**Choice.** The fixed words (DEC-032) name the rally ID, the other party's name,
the referee and reference (or "no referee"), the party's role label, the round
(n/limit), and the next action: act in the referee's system, or send to the other
party, or `rally-close`. They carry no peer or referee text.

**Consequences.** One pure core function builds all rally notice words; tests
cover each state.
