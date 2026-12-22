# ISS-006: tail-test live message checks are skipped when the event is missed

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Found at SL-007 PHASE-11 (side task: why the `:human` suite's check count varies, 1346-1348, with no Lisp change).

`broker/t/tail-test.lisp`, test `history-and-live-ack-of-a-notice-carry-the-retired-launch-and-projects` (about line 921):
`(when live-message (tail-expect-message live-message ...))` has no preceding assertion that the live message event arrived.
If `live-events` misses it, six checks are skipped and the test still passes. The same shape guards `(when (first acks) ...)`,
but that one is preceded by `(is (= 1 (length acks)))`.

Fix: assert `live-message` is found before the `when` (one line), after confirming the event is guaranteed to be collected
(the message precedes the ack in stream order and `tail-collect-until` stops on the ack). Run `:human` several times after.

The count variance itself is not this: `tail-history-and-live-partition-concurrent-sends-without-loss-or-duplicates`
(about line 353) asserts once per live event, and how many of 16 concurrent sends land in history is a race. Every run still
checks every ID is seen once; that is only a loop counting checks.
