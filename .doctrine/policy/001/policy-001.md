# POL-001: Every check passes before code is committed

## Statement

1. `just gate` passes before every commit that changes code, tests, the build or the checks themselves. It runs the format
   check, typecheck, lint for both languages, and all tests.
2. Lint allows no warnings. A suppression covers the smallest possible scope and states its reason beside it.
3. A failing check is fixed, whoever broke it.
4. Removing a check, or loosening a lint rule for the whole project, needs the user's agreement.
5. A new kind of test or lint joins the gate. One that cannot run there, for example because it needs a real harness, is listed
   in `docs/development.md` with when to run it.
6. Tests have time budgets. Going over one is reported, and does not fail the gate. Bring the time back down, or agree a new
   budget with the user.

   | What | Budget | Applies |
   |---|---|---|
   | Unit tests: no database, process or network | 5 s | Once they are separate from the database tests |
   | The whole gate | 30 s | Now |

## Rationale

Agents write most of the code here. A gate that always passes means that a new failure belongs to the change in hand. It is
cheap: it takes under 4 seconds today. The budgets keep it cheap enough to run on every commit. They do not fail the gate,
because a busy machine runs slower.

## Scope

All code in the repository except `spikes/`, which holds throwaway probes. Commits that change only documents or Doctrine
records do not need the gate.

## Verification

`doctrine check gate` at the end of each phase, and `doctrine check commit` before a commit; both run `just gate`. Nothing
enforces it yet: there is no commit hook or CI. `just gate` prints its time against its budget.

## References

- CHR-003 (the gate) and CHR-004 (the tools it runs)
- `docs/development.md`
