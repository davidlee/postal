`doctrine slice verify-vt <id>` checks each VT row's `keywords` in its `test_file` as exact, case-sensitive substrings. The test gate does not run it, so a phase can end with the gate green and the VT check red. SL-008 reached audit with 5 failing rows (RV-050 F-1), though the behaviour of every one was tested.

Typical misses:
- A review-finding citation (`RV-045 F-13`) the plan asks the test author to write, left unwritten. Tests often cite in a hyphenated name (`…-RV-045-F-29`), which does not match the spaced form.
- Case: `UNWIND-PROTECT` in a Lisp docstring does not match `unwind-protect`.
- A witness that moved in a later phase, as the plan foresaw (PHASE-07/VT-6's marker test became PHASE-08's real-run test). Plan criteria are immutable, so cite the old row at the new witness.
- A citation that belongs in a config file (tsconfig.json accepts `//` comments).

How to apply: run verify-vt at each phase close, beside the gate, and fix a miss by adding the citation where the witness is, never by changing a test assertion.