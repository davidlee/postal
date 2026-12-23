# IMP-011: No separate turn notice when the message that passes the turn is itself delivered

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

**Origin:** 2026-12-23, first real use of rallies (EVD-044): orrery SL-051.

**Seen.** In the two rallies without a referee, each pass delivered two
items: the peer's message, and a `turn-notice` ("your turn in rally … round
n/20") that the inbox asks to be acked with `postal_ack`. The designer made
21 `postal_ack` calls and the critic 17. The turn state was already in the
sender's result (`rally.turn: passed, woken: …`). The receiver could infer it
from the message's arrival.

**Improvement.** When the message that passes the turn is itself delivered
to the new holder, carry the turn state on that delivery (for example a
`rally` line in its inbox header) and send no separate turn-notice. Keep the
notice where no message carries the turn: a referee's pass, a reminder, an
open or an end. Or, with less change, let `postal_inbox` acknowledge the
notices it shows.

**Minor, same area.** `postal_rally_open` with a referee answers "binding …
the outcome comes as a notice". The opener learnt who held the first turn
from a notice 2 min 20 s later. When the referee answers at once, the open's
own answer could name the holder.

**Related:** ISS-008 (notices render as letters from nobody).
