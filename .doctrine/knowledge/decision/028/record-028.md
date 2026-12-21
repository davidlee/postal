The user agreed on 2026-12-21, in the SL-006 design (inq-5, inq-6 and inq-7).

- **`hints`**: one row for each attempt to wake a launch: ID, launch, start, outcome (`requested`, `no-effect`, `uncertain`, or null while attempting), end, and the adapter's reason. A unique index allows one row without an outcome for each launch.
- **`wakes`**: one row for each delivery that should wake someone: status, attempts, the last hint that covered it, and when it was first seen.
- **`deliveries.reply_to`**: nullable, to find the first reply to a delivery.

**Derived, not stored**

- A hint is *outstanding* when it is the launch's last, was `requested` less than 10 minutes ago, and none of the mail that it covered has been seen.
- The *pause* lasts 10 s after the end of a last hint that had no effect.
- A delivery without a row in `wakes` is `quiet`. Mail from before the migration has none, so it is quiet, and the upgrade causes no burst of wakes.

**Seen.** The rule that picks the deliveries that fit an inbox answer also returns a fact that marks exactly those as seen. Only an unseen wake causes a write. `ack` and `reply` count as seeing too. An inbox answer that is lost on its way still counts: the mail stays pending and is mentioned at the next turn start.



**Note, 2026-12-21, from the review of the design.** The rationale says that old mail needs no migration of data. The migration does have one such step: it sets `reply_to` on replies from before the upgrade, so that DEC-034 covers them. The choice is unchanged: two tables, and old mail is quiet. The user agreed when accepting the design.