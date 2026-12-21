# Notes SL-006: Wakes and send cap

## Harvest
<!-- single-copy: updated in place each harvest; ids only, never restated content -->
fresh-as-of: 2026-12-21 · status design, no design run yet · f557367

### Produced
- slice scope, selectors and relations (98c1dee); EVD-041 (f557367)
- research round: `research/research.md` (gitignored; `raw/` beside it)

### Learned
- EVD-041

### Open
- the design questions below, and the open questions in `slice-006.md`
- RSK-001 (the user rules on it in design), RSK-003 (fixed in this slice)
- `docs/brief-v0.1.md` §9: the CLI comes after wakes (DEC-017, DEC-019)

## User rulings

- 2026-12-21: go to wakes in the real harnesses before the CLI. Steps 5 and 6 are one slice; split it if the design gets unwieldy.

## Questions that the research adds

1. **Who writes a wake to a connection.** Only the connection's own thread may write (`broker/socket-server.lisp:3-13`), and it waits in a read between
   requests. Effects run on the thread that made the change (`broker/broker.lisp:164-188`), so an effect that waits delays a sender's answer or the check of every launch.
2. **Coverage makes `inbox` write.** It has to cover exactly the deliveries that were shown (`more: true` leaves some out). SL-005 records nothing for a read.
3. **Time between attempts.** The brief allows three attempts and gives no interval. Quick failures would end in `failed` at once.
4. **Mail from before the migration** has no wake state. Leaning to `quiet`, which avoids a burst of wakes at the upgrade.
5. **`CODEX_HOME`** does not reach Codex's postal server, so `codex queue` uses `~/.codex`. This matters for a session with another home.
6. **A silent failure in Claude.** Its inbox answers a dropped message like a good one (EVD-041), so a wake that is `requested` can have had no effect. Turn reports could show it.

Adapters that run today leave `wake` out of their hello. If dispatch respects that, the broker can be upgraded before them.
