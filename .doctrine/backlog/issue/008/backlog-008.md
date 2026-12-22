# ISS-008: Human postal inbox renders turn and rally notices as letters from nobody

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Found during SL-008 (PHASE-10 hand-forward, filed in PHASE-11). `cli/format.ts` `recordInbox` special-cases only
`kind: "stranded-notice"`; a `turn-notice` or `rally-notice` delivery falls through to the letter line, reading
`from`/`from_project` that a notice does not carry. The human can receive a `rally-notice` (a stalled rally's human
notice, `:message-sent` with `:launch nil`, PHASE-04). Design §8 ("The human's CLI") names only `rally show/stop`, and
PHASE-10/EX-3 did not name `postal inbox`, so it is outside SL-008's criteria. Fix: a notice line beside
`recordInboxNotice` showing the kind, rally short ID and the text preview.
