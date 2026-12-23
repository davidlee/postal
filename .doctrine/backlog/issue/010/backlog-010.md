# ISS-010: The message that reaches a rally's limit arrives quiet after rally-ended

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Found in SL-008's PHASE-18 trial rally 850a1337. The holder's message in the last round passes the turn and so reaches the
limit: the broker records `rally-ended limit` and the message is delivered `wake=quiet`, with quiet rally-notices to both. The
partner sees the closing message (here, the agreed list) only when it next reads its inbox. Possibly as designed (a rally that
has ended wakes nobody). Decide whether the message that ends a rally by its limit should wake its recipient once.
