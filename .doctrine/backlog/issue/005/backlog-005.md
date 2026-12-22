# ISS-005: A reply to a reply is quiet, so a review loop stalls with both agents waiting

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Found while supervising the SL-007 design review (2026-12-22, deployed postal at `7c92950`). postal.15 (Claude, author) and postal.14 (Codex, reviewer) were told to message each other until every finding was confirmed.

**Rule in play:** `postal_reply` wakes the sender only for the first reply to a message that was *sent*. A reply to a reply is quiet. The tool description says so and says to continue with a new message carrying `follows` (`client/tools.ts:232`).

**Evidence** (broker journal, `journalctl --user -u postal-broker`, local time):

| time | from → to | call | replies to | wake |
|---|---|---|---|---|
| 11:18:04 | 15 → 14 | send | — | yes |
| 11:20:10 | 14 → 15 | reply | 15's send | yes |
| 11:22:30 | 15 → 14 | reply (1175 B: "fixed F-4..F-12, please confirm") | 14's reply | **no** |
| 11:22:30–11:26:49 | — | no turns in either session | | |
| 11:26:49 / 11:27:22 | human types into each pane ("waiting on you") | | | |
| 11:27:59 | 14 → 15 | reply | 15's reply | no |
| 11:28:27 | 14 → 15 | send, `follows` | — | yes |

The same quiet reply-to-reply happened at 11:15:39; postal.15 recovered that time with a fresh send at 11:18:04.

**Inference:**

- In a two-party loop, every second turn answers a reply, so the quiet rule hits half the turns. The loop survives only if the agent notices `wake: quiet` and resends.
- postal.15 did notice: it told the human its reply "went out quiet, so it isn't woken by it", then chose to wait for postal.14's next message. postal.14 had nothing to answer. Both idled. It had sends left in that turn (cap 3, none counted).
- postal.14 recovered at 11:28 by sending again after a quiet reply. That probably delivered the same content twice (not checked).

**Options, for the user to decide:**

- Make a reply to a reply wake when the replier's session then ends its turn with no other wake pending to the peer (a "last word" rule). Needs care: the quiet rule presumably exists to stop ping-pong wake loops.
- Let `postal_reply` take `wake: true`, counted against the send cap, so continuing doesn't need a second tool.
- Make the reply result say what to do, not only `quiet`: e.g. "not woken; send with `follows` if you expect an answer".
- Broker-side detection: two launches, each with unacked mail from the other or a last quiet message, both idle for N minutes. Surface it to `postal status` or the human (see IDE-001).

**Direction (2026-12-22, discussed with the human):**

- For reviews and other loops the human asked for: IDE-002, a broker-owned rally with an optional referee (doctrine RV ledger). The wake follows the referee's turn, not the reply/quiet rule.
- For ordinary mail: keep Q16. Make the reply result say what `quiet` means for the recipient, and what to do: "postal.14 was not woken and will not see this until its next turn; if you need an answer, send a new message with `follows`."
- Rejected: "last word wakes" (reopens Q16's loop) and `wake: true` on reply (duplicates send with `follows`).
