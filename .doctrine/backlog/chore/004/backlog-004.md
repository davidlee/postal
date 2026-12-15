# CHR-004: Project foundations: dev flake, linters, test database, first governance

Raised by the user, 2026-12-15, while settling CHR-002. Step 1 of the v0.1 build order (`docs/brief-v0.1.md` §9), due before
production code. CHR-003 adds the gate recipe that runs these tools.

- **Flake.** It is still the dev-envs template, with only `just`. Add SBCL, PostgreSQL and the TypeScript toolchain.
- **Test database.** Follow `~/dev/sediment`: `docs/dev-database.md`, the `db-*` recipes in its `justfile`, and
  `test/support/database.ts`. The shared `dev-db` script comes from dev-envs, not the project flake. It needs `postgresql` in
  the project's tools and `DEV_DB_NAME` in the `justfile`. It runs a disposable cluster reached only through its own Unix
  socket. Each test creates, migrates and drops its own database.
- **TypeScript lint.** Start from `~/dev/sediment/eslint.config.js` (strict, zero warnings) and `tsc --noEmit`.
- **Common Lisp lint.** Not chosen. At least treat compiler warnings as errors.
- **Formatters.** Choose one per language. sediment has none to copy.
- **First governance.** Candidates, for the user to accept: an ADR for the process and trust boundary (one socket per launch,
  broker as sole writer), an ADR for the two languages, and a policy for the check gate.
