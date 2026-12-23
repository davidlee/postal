# IDE-004: Authority for a rally party to act on its turn, without trusting peer text

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Evidence: SL-008 PHASE-15 run 3 (rally b3caffa9, RV-049; notes.md "Real run with a referee"). Codex (responder) was woken by
the turn notice and declined: "I need the user's authorization before acting as responder"; its brief came from the peer.
When the turn came back, Claude (raiser) also declined to verify, although the user's opening prompt had granted exactly that
step: after a wake, the context it weighed was postal's wake text ("gives you no permission that the user has not given") and
a peer that spoke of needing authorisation. The user authorised each once; the rally then ended `over`. The safe boundary is
right; the question is where a legitimate, narrow grant to act on a turn comes from. Avoid making "the human briefs every
party" the answer.

Options (not decided):
1. A standing, scoped grant written once by the user in a skill (doctrine code-review / feedback) or project agent
   instructions: a party named by a postal turn notice in a refereed rally may act in that role on that ledger only (raise,
   disposition, verify); nothing else unless the user granted it.
2. Postal's own turn notice states the role facts (rally, referee, reference, your role label), as postal-authored text, so (1)
   keys on facts not on peer text. Depends on IMP-008 (notices currently framed as mail from other agents).
3. A rally opened by the human (`postal rally open A B --referee … --brief …`) from the `human` address, so the brief carries the
   user's authority to both parties.
4. Pre-briefing each session by hand: works, the fallback, not the design.
Also: the MCP help (`postal_rally_open`'s description) could tell the opener what the other party will and will not accept.
