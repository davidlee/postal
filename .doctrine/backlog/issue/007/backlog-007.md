# ISS-007: human status objects lack to_project and retired flags; inbox lacks from_retired

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Found at SL-007 PHASE-11 (the CLI).

Design §4 (commitment C-77): "Every object the broker returns for a delivery carries both parties and both projects
(`from_project`, `to_project`; `null` for `human`), in `inbox`, `status`, `thread`, `queues` …". The broker's `status`
delivery objects (`broker/core/mail.lisp`, `status` answer, about line 454) carry only `recipient`, `state`, `wake`: no
`to_project`. No plan criterion of PHASE-01..10 checks it (C-77's `satisfied_by` names no status criterion).

Design §8 (C-143, F-7) prints a party by name while live and by full launch ID once retired. The human's `inbox` letters
(`entry-object`, `from`) and `status` deliveries (`recipient`) carry no retired flag, so the CLI cannot tell; PHASE-11 prints
the full launch ID there (always safe under F-7, verbose).

Fix (broker, additive): `status` deliveries gain `to_project` and `to_retired`; the human's inbox letters gain
`from_retired`. Then `cli/format.ts` (`recordStatusDelivery`, `recordInbox`) passes the flags to `party`. Candidate for
PHASE-13 or a follow-up; flag at audit.
