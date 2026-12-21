# Notes SL-006: Wakes and send cap

## Harvest
<!-- single-copy: updated in place each harvest; ids only, never restated content -->
fresh-as-of: 2026-12-21 · design run, stage inquiring, revision 20 · committed on top of 99ae399

### Produced
- slice scope, selectors and relations (98c1dee); EVD-041 (f557367)
- research round: `research/research.md` (gitignored; `raw/` beside it)
- DEC-026, DEC-027, DEC-028, DEC-029, DEC-030, DEC-031

### Learned
- EVD-041

### Open
- inq-11 (RSK-001, the user rules), inq-12 (real adapters), inq-13 (split): `doctrine design tree SL-006`
- RSK-003 (fixed in this slice)
- the scope in `slice-006.md` against DEC-026 to DEC-031, before drafting
- `docs/brief-v0.1.md` §9: the CLI comes after wakes (DEC-017, DEC-019)

## User rulings

- 2026-12-21: go to wakes in the real harnesses before the CLI. Steps 5 and 6 are one slice; split it if the design gets unwieldy.

## Questions that the research adds

Answered: 1 by DEC-026, 2 and 4 by DEC-028, 3 by DEC-027. Open: 5 (inq-12) and 6.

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

## Leanings, not yet put to the user (2026-12-21)

For the open questions:

- **inq-11, RSK-001.** `postal_inbox` already shows whether a sender was jailed, the hint carries no peer text, and Claude adds a warning of its own (EVD-041). Codex and pi add
  none on record. Options are in the risk.
- **inq-12.** Name `CODEX_HOME` in Codex's `env_vars`; not checked what Codex does when it is unset. Not checked either: which exit code goes with "message was queued, but could
  not resume thread" (EVD-001). An adapter should report an error only when it knows that nothing happened. If it is not sure, the wake must end `uncertain`.
- **inq-13.** Keep the slice whole: broker and stubs first, then the real adapters. DEC-026 leaves no structural reason to split.

For the draft:

- "None of the mail it covered has been seen" (DEC-028) means that seeing any of it ends the outstanding hint.
- An attempt that fails after its mail was seen gives `unneeded`, with no retry. A result that arrives after `uncertain` changes nothing.
- When a launch retires, no check visits it again: its `waiting` wakes become `unneeded` and its `attempting` one `uncertain`, in that transaction.
- The broker must read `result` and `error` lines from an adapter. Today it reads only requests.
- `client/connection.ts` has one time limit for all requests (15 s for tools). pi's turn report needs 1 s, and must not be sent again later.
- Upgrade order: the broker first. The hook is read from disk at each event, so running Claude and Codex sessions report turns as soon as the install changes. Their MCP servers and
  pi's extension stay old until a restart.

**`doctrine design apply`.** Nodes in one payload are applied in text order, so `inq-10` comes before `inq-9`: declare parents and needs in an earlier payload. `provenance` is an
object: `{"provenance": "agent-proposed"}`.
