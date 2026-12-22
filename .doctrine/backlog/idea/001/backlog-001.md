# IDE-001: An operator agent that supervises an agent thread and closes the gaps it finds

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

**Origin:** 2026-12-22, SL-007 design review between postal.15 (Claude) and postal.14 (Codex). The human set up a third agent to watch the thread.

**Role of the operator:**

- Watch an agent collaboration thread until it reaches its stated end (e.g. "all findings green, move to reviewing, hand over").
- Unstick it when needed, by typing into a pane through zmx (direct entry).
- Correlate what each agent says it is doing with the broker's journal and database (`message-sent`, `wake`, `turn-started`, acks) to find why a thread stopped.
- Record each blocker as a backlog item and work out how postal could close it, while postal is in beta.

**First catch:** ISS-005. A quiet reply-to-reply left both agents waiting for 4–5 minutes. Found from the journal in minutes once the operator knew which fields to read.

**Open questions:**

- Is this a skill (prompt + checklist), a postal feature (stall detection, `postal thread`), or both? SL-007's `tail` and thread view would give an operator most of what it reads today from `journalctl` and `psql`.
- What may it do on its own? Nudging a pane is mild. Answering for an agent, or moving a design run between stages, is not.
- How does it learn about a stall without polling? A broker event for "both parties idle with a quiet last word" would serve it and the human.
