# ISS-010: The message that reaches a rally's limit arrives quiet after rally-ended

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Found in SL-008's PHASE-18 trial rally 850a1337. The holder's message in the last round passes the turn and so reaches the
limit: the broker records `rally-ended limit` and the message is delivered `wake=quiet`, with quiet rally-notices to both. The
partner sees the closing message (here, the agreed list) only when it next reads its inbox. Possibly as designed (a rally that
has ended wakes nobody). Decide whether the message that ends a rally by its limit should wake its recipient once.

## Seen again, ended by a referee (2026-12-23, EVD-044)

orrery SL-051's refereed rally f4412f8a (`doctrine-rv`, RV-289) ended
`over` at 11:27:08 UTC. The broker sent both rally-notices with
`wake=null`. The responder still had work to do: conclude its review steps
and bring the acceptance brief to the human. It sat idle for 17 minutes,
until the human typed. So "an ended rally wakes nobody" costs more than the
limit case above shows. Proposal: an ending wakes, once, each party the
referee's last answer leaves with an action (here the responder), or the
opener when no referee says. Decide together with ISS-012.
