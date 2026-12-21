# ISS-002: Claude drops a hint that is identical to the one before it, and the mail waits up to 10 minutes

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Found in SL-006 PHASE-15, one to many (2026-12-22, Claude Code 2.1.353, postal db028ca).

Four pi sessions answered a jailed Claude (postal.15). The first reply's hint (8cc30879, 01:00:09) woke it. The second (dec9bb78, 01:00:10) came during that turn. Claude showed "Dropped a peer
message from unknown: identical to the previous message from this sender" and started no turn for it. Its inbox had closed as after any post, so the outcome was `requested`. The broker then held
the third reply back, because an unseen `requested` hint delays later mail for up to 10 minutes. Two of the replies were still unseen three minutes later.

**Known of the rule:** hints 60 s and 106 s apart both woke a Claude; 1 s apart, the second was dropped. The window between is not measured. The program also has a text for a sender that exceeds
"the peer message rate limit", which was not met.

**Effect:** a Claude that gets two answers close together may sleep on the second. That is the normal case for one agent that asks several others.

**Likely fix, not tried:** something in Claude's hint that differs each time, such as the hint's ID. DEC-032 calls the hint one fixed text, so this needs the user's decision.

**2026-12-22:** the user agreed to a differing text. Claude's hint now ends with ` (Wake <start of the hint's ID>.)`. Tested with a fake inbox only: that Claude 2.1.353 then takes two hints within a second is
not shown. If it is not enough (its check may ignore small differences), look at the 10 minutes that an unseen `requested` hint holds later mail. Close this once one to many passes.

**Resolved, 2026-12-22 (postal 7c92950, Claude Code 2.1.353):** one to many passed. A jailed Claude got four hints within 7 s, the first two 1 s apart, and dropped none. Evidence: SL-006's `notes.md`, "One to many, second round".
