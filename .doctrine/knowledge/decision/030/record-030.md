The user agreed on 2026-12-21, in the SL-006 design (inq-9). `launches` gains `turn`, `sends` and `send_cap` (null means the default, 3).

| Event | Effect on the count |
|---|---|
| An accepted `send`, quiet or not | +1 |
| The first reply to a delivery, or any `ack` | free |
| A second reply to the same delivery | +1, and it is quiet |
| A refused request, or a retry with the same request ID | none |
| `report-turn` with a turn other than the current one | back to 0 |
| A new run in the launch | the turn becomes unknown |

- At the cap the request is refused with `cap-reached`, and the message says what is still free and when the count starts again. This is checked last, so a wrong address keeps its own error.
- **While the turn is unknown there is no cap.** An adapter from before this slice never reports a turn, so with a cap its session would be stuck for good after three sends. The cap limits cost and is not a security control (brief v0.1 section 6).