# CHR-003: Add a check gate recipe before the first production code

`doctrine check gate` fails because the `justfile` has no `gate` recipe, and the repo has no linter. This was accepted for
SL-001's throwaway probes (RV-004 F-6). Before the first production code, add a recipe that runs the tests, a linter and a format check.

## Outcome, 2026-12-15

Worked directly from this chore, with the user's agreement, without a slice. `just gate` runs the format check, typecheck, both
lints and the tests. `just check` is an alias for it, so `doctrine check gate` and `doctrine check commit` agree. `just prove`
runs the static checks alone. POL-001 (every check passes before code is committed) is the policy, accepted by the user
2026-12-15 with time budgets for the gate and the unit tests.
