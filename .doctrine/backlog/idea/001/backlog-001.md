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

## Second use, and a new duty: drive a handover at context exhaustion (2026-12-23)

orrery SL-051 (EVD-044). A Claude session checked both seats' panes through
zmx every 15 minutes, on a session-only cron. It read `zmx history <name>
--screen`, judged each seat working, waiting its turn, stalled, or blocked on
a prompt, and was allowed to approve narrow prompts and type nudges. It
caught the designer idle after the referee ended the rally (ISS-010) at the
next check. It also correlated with `journalctl` afterwards.

**Context exhaustion.** In a long rally an agent passes its "best before"
context. The human had to force a handover for the designer at about 280k,
where quality declines and costs mount. Postal does not cause this, and the
remedy is harness-specific. But the operator has what it needs:

- **Signals.** Claude Code's status line shows context size and percentage
  (for example `[261k · 65%]`), readable from `zmx history --screen`. The
  harness transcript's size, or a reported token count (IMP-006), is a better
  signal than the screen.
- **Act.** At a threshold, and only between turns (the seat is idle, and
  does not hold the turn, or its turn just passed), the operator types the
  handover request into the pane through `zmx send`. The agent writes its
  handover, the operator starts or clears a fresh conversation on the same
  launch, and types the continuation. The rally is closed and reopened, as
  SL-051's designer did by hand: close with a handover note, and reopen
  from the fresh conversation.
- **Better, with postal's help.** Let a rally survive a conversation change
  on the same launch (`conversation-changed` is already logged), so the
  operator need not close and reopen it. Hold the peer's wake while the
  handover runs.

**Open questions.** Who sets the threshold, per harness and model? Is the
handover the operator's to start, or only to propose to the human? Typing
into a pane is mild; clearing a conversation is not easy to reverse.
