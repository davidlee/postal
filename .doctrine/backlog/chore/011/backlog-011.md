# CHR-011: Restore gate headroom under 30 s and catch the unexplained test-broker failure

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

From the SL-008 audit (RV-050 F-9). At e1fef71 the gate runs 29–31 s against its 30 s budget (`just gate` printed
"OVER" once); test-broker, 22–24 s, is the critical path. test-rally grew to 19–20 s, off the critical path for now.
Any new broker test will exceed the budget.

Also: test-broker failed once in 9 gate runs during SL-008 PHASE-14 (notes.md, Autonomy log); the output was not
kept and the failure did not reproduce. Keep the output of the next failure (e.g. tee each part's log to a kept file).

Do: find what test-broker spends its time on, and split or speed it without dropping tests or the deterministic
designs (aged rows, latches, injected limits). Remedies that change the budget itself are the user's call.
