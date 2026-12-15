# CHR-003: Add a check gate recipe before the first production code

`doctrine check gate` fails because the `justfile` has no `gate` recipe, and the repo has no linter. This was accepted for
SL-001's throwaway probes (RV-004 F-6). Before the first production code, add a recipe that runs the tests, a linter and a format check.
