**Setup.** As in the Codex wake record, `required = true`, launch codex-7, 2026-12-15, UTC. Conversation A, `/new` to B, `/resume` to A.

| adapter | conversation | started | connected | after the broker restart |
|---|---|---|---|---|
| `aec3c75e` | A, first | before 11:03:26 | until the return to A | gone |
| `bd931e2d` | B | 11:03:32.795 | 11:03:32.840 | reconnected second |
| `9c3a968a` | A, again | 11:03:47.512 | 11:03:47.556 | reconnected first |

- Before the restart: wake `4d04ef32` through B's adapter and `fd08da4a` through A's. Both started a turn in A.
- After the restart and one prompt: `f3b6a81b` through A's and `f9fbe0a5` through B's. Both started a turn in A.
- `postal_probe` from A went through `9c3a968a` and showed A's thread ID.

**Meaning.** DEC-004 holds. The fear that a quick return reuses A's first adapter, so that the newest is the wrong one, did not come
true. The trial with `thread_unload_delay_secs = 0` was dropped, because nothing is left for it to fix.

**Supports:** old adapter reconnecting, Codex: verified. "Newest" must mean the latest start time, not the latest connection.
