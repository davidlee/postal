# Review RV-002 — design of SL-001

Adversarial-review ledger. Structured findings live in the sister
ledger toml; this prose companion carries the reviewer's framing.

## Brief

This pass reads the whole draft cold (commit e362f84, run revision 35). It asks whether an operator
could run each probe from the text alone, and whether a wrong setup could pass for a harness result.
Claims about harness behaviour were checked against the staged sources, the Codex source at tag
`rust-v0.177.3`, and this host (Claude Code 2.1.346, codex-cli 0.177.3, Node 26.14.0).

**Reviewer:** Claude Opus 5.5, in a fresh session. It is the same model family as the author, so it is
not an independent critic. Three earlier Codex passes were relayed by the user as text and were
integrated before this ledger existed. They are not recorded here.
