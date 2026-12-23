# ISS-009: Stop refusal text says 'in a turn'; the budget is per hold

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Found in SL-008's PHASE-18 trial (notes.md, "Trial without a referee"). The Stop guard's refusal ends "after 3 refusals in a
turn postal lets you stop" (design.md §7, l.899; `client/rally-text.ts`). The budget is per hold (DEC-058): it resets only at a
pass. In the preflight, after a nudge woke the holder into a new turn, the agent expected a fresh budget and its stop was
allowed at once. Fix: "after 3 refusals while you hold the turn", in the design text and the code together.
