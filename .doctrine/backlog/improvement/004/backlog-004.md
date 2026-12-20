# IMP-004: Let an agent check a send whose answer was lost

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

When the broker's answer to a `postal_send` does not arrive within 15 s, the tool fails with `no-answer`, and its text says to check
`postal_status` or `postal_inbox` before sending again (SL-005 design §4). `status` needs the message ID, which was in the lost answer, so the
agent cannot tell whether the message was stored. It may send the message twice, or not at all. A lost `reply` does not have this problem.

Options: a list of the launch's sent mail, or a retry key that the agent can give again. Both change the tools or the protocol.

Found in SL-005, PHASE-06. The user agreed on 2026-12-20 to leave SL-005 as designed and fix this later.
