# IMP-010: A turn holder can declare that it waits for the human: its stop is allowed at once, no nudges, the human is told

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

**Origin:** 2026-12-23, first real use of rallies (EVD-044): orrery SL-051,
rally 67919c5c.

**Seen.** At 10:44 UTC the designer (orrery.82, Claude, about 145k context)
held the turn because its next step needed the human's choice. A send to the
critic would have woken it for nothing. Its stop was refused three times
(DEC-058), each a full model turn. Once the stop was allowed, the broker
nudged (`rally-nudged nudges=1`, DEC-059), which woke the designer again
only to ack "still your turn". The human answered at 10:48. A human away
longer would have cost a second nudge before the rally stalled.

**Improvement.** The holder says it is waiting for the human, for example
`postal_rally_hold {reason}` or a flag on the stop. Then:

- the stop is allowed at once, with no refusals;
- no nudge is sent while the hold lasts;
- the human is told at once, as the stalled path already does (DEC-059);
- the hold ends when the holder's next turn starts, whatever starts it.

**Open questions.** Can a holder abuse the hold to drop the ball? The broker
cannot check that a human was really asked, so the human's notice is the
control. Should a hold count against the rally's limit?

**Related:** DEC-058, DEC-059, RSK-004, IDE-001.
