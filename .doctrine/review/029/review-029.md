# Review RV-029 — code-review of SL-004

Adversarial-review ledger. Structured findings live in the sister
ledger toml; this prose companion carries the reviewer's framing.

## Brief

Subject: ~/flakes 88770d0f (SL-004 PHASE-05). Per-phase review: the change reaches every production
Claude, Codex and pi jail launcher. Lines of attack: the snippet under the launcher's
`set -euo pipefail`; reader rule (C-10/C-20); maker default vs caller args and `hostIntegrations`
(C-21..C-23); gateway wrap and subagents (does add-runtime run once?); the test's oracle strength and
the route control (C-47, C-57); README and SPEC-003 rows against C-24; values spliced into shell.

## Synthesis

**Overall**: solid.

**Synopsis**: The module is the design's text but for the SC1007 line (ledger C-19 variance). It is
correct under `set -euo pipefail`: the call is an `if` condition, the here-string reader handles a value
containing `=` and a missing final newline, and every exit other than 0 is a quiet failure that leaves
the jail starting. The maker default sits before `// args`, so `pi-research` registers as `pi` and an
explicit null wins. `hostIntegrations = false` drops it. A gateway jail wraps the inner launcher, and
subagents run in-jail wrappers, so the snippet runs once per start. The test is behavioural: an exact
single call per maker, consecutive argv triples, proof that the jail started in every case, an
unknown key ignored, and off cases with the stub present and absent. The two VA-2 controls fail it.
Two findings, both fixed in e3f68367. F-1: `postalHarness` was spliced unescaped into the launcher
with no check; it is now asserted at evaluation, as `homeName` is. F-2: the test derived its
expected labels from a name rule; they are now stated. Accepted: existing jail tests now print the
DEC-014 warning (9 lines), because they launch registering jails with no `postal-launch`. The
F-1 assert is checked by hand (an eval with `pi;true` throws), not by a check.

**Haiku**:
Before the jail shuts,
one call asks the host for mail;
silence still lets in.
