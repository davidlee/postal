# ISS-011: Resolve stop deadlines across rally state changes

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

RV-049 F-1: an unresolved stop attempt started while binding or paused can remain in the same hold until the rally opens; the deadline tick then records an allowed stop and drop marker. In the binding case it can predate the first turn notice; in the paused case it may predate a resumption. This can trigger an immediate nudge and consume a nudge budget.

Design §4 tick step 3 keys on the state at the tick; §7 rule 6 and DEC-059 require examination of when a stop counts toward the holder and notice. Resolve the contract before changing behavior, including pending attempts across pause, resume, binding and nudge. Attempt age relative to the current notice alone cannot distinguish an attempt started while paused after that notice. Add regression tests for the chosen semantics and verify both deadline and polling paths.
