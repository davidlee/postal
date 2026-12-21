The user agreed on 2026-12-21, in the SL-006 design (inq-4).

| What happens to the attempt | Wake becomes |
|---|---|
| The adapter reports success | `requested` |
| The adapter reports an error, so nothing happened | `waiting`; `failed` after the third time |
| No result within 30 s (DEC-007) | `uncertain`, never repeated |
| The connection is lost, or the broker restarts | `uncertain`, never repeated |

- **Pause.** After an attempt with no effect, the launch gets no other for 10 s, also not for mail that arrives meanwhile. It is a starting value to tune.
- **Count.** Attempts are counted for each delivery. Newer mail still gets its own three.
- **Lost connections and restarts share one rule.** The broker remembers in memory which connection carries the attempt. A stored `attempting` that no live connection carries becomes `uncertain` at the next check.