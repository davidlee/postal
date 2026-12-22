# RSK-001: A jailed sender can wake an unjailed agent: host acts on jail input

Raised as RV-001 F-8.

**Risk.** In the briefs, jailed and unjailed orchestrators are peers (brief-full Q1), and direct
sends wake the recipient by default (brief-v0.1 §4). When a jailed agent wakes an unjailed one,
possibly in auto mode, the unjailed agent starts a model turn with host tools and the jail's text
in its context. zmux RFC-001 R6 says nothing a jail sends may make the host act, except deliver
text. zmux jails exist because agents are not fully trusted (zmux DEC-021). So a wake is prompt
injection across the jail boundary.

**Status.** Accepted for now by the user, 2026-12-15. Tracked, not mitigated.
Accepted again by the user, 2026-12-21, now that SL-006 builds wakes: jailed senders wake unjailed agents, and the hint warns
that mail is not from the user (DEC-032). Nothing enforces the warning.

**Mitigations to weigh later:**
- Mark the jail origin in the wake hint and inbox framing. rhizome wraps peer text and marks it
  untrusted.
- Make jail→unjailed sends quiet: deliver without waking.
- Gate wakes on the recipient's permission mode.

**Related:** RV-001 (F-8), RFC-001, zmux RFC-001 (R6), zmux DEC-021.

**Rallies (SL-008), decided by the human, 2026-12-22: downwards only.** An unjailed agent may open a rally with a jailed agent; a jailed agent may not open one with an unjailed agent (the broker refuses). In a rally the unjailed agent opened, the jailed party's turns wake it repeatedly, up to the round limit (20 round trips by default). The unjailed opener accepted that by opening. This widens the exposure from one wake per send to one per turn, for rallies the unjailed side chose.

**Rally referees (SL-008, DEC-062), decided by the human, 2026-12-22.** Jailed pairs may open a rally with a referee. The referee runs outside the jail, as the broker, in a worktree the jailed parties can write, with a reference they chose. So jailed agents choose what an unjailed program reads. Bounded by a fixed reference grammar (no option injection) and the rule that a referee only reads and runs nothing taken from the worktree. doctrine-rv meets the rule: `doctrine show` starts no child process (strace, 2026-12-22). Raised as RV-041 F-5.
