# ISS-012: Clarify end notices for binding rallies

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

RV-049 F-2: a rally ending while binding as closed, stopped, faulted or party-gone can send a quiet end notice to the non-opener before any turn notice. SL-008 design §4 says the other party learns of the rally only from its first turn notice, whereas §2 and DEC-052 specify end notices to both parties except the explicitly refused case. DEC-049 prohibits waking the other party before binding; the current end notice is quiet.

Resolve the apparent contract conflict with the user before changing behavior: either permit a quiet end notice as the first word, or extend the exception for binding ends while accounting for who retired and who closed. Pin the chosen behavior with binding-end tests.
