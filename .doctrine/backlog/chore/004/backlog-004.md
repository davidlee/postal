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

## Outcome, 2026-12-15

Worked directly from this chore. The user waived the slice and plan. How to use the tools: `docs/development.md`.

| Part | Choice |
|---|---|
| Common Lisp libraries | nixpkgs, through `sbcl.withPackages`. Use `buildASDFSystem` when there is a broker to package. |
| PostgreSQL driver | Postmodern. Tried against PostgreSQL 18.7 over a custom socket directory. |
| Common Lisp lint and tests | orrery's zero-warning recompile, without its layer check; FiveAM |
| TypeScript lint | malebolge's ESLint and `tsconfig`, which replace sediment's as the starting point |
| Formatter | Biome for TypeScript and JSON |
| Test database | `dev-db`, with a Lisp helper: the broker is the only writer, so sediment's TypeScript helper does not fit |
| Governance | ADR-001 (trust boundary) and ADR-002 (languages), accepted by the user 2026-12-15 |

**Left for later**

- **Migrations:** cl-migratum is the provisional choice; confirm it with the first schema. From its source (not run): a
  migration and its "applied" record commit in separate transactions, so a crash between them loses the record. A migration
  with an ID older than the latest applied one is skipped silently. Its driver opens its own global connection.
  - Rejected: database-migrations. Migrations are Lisp forms, and each query runs on its own connection.
  - Rejected: postmodern-passenger-pigeon. Migrations are Lisp files, and it is not in our nixpkgs.
- **Peer authentication:** Postmodern's documentation lists only md5 and SCRAM as tested. CHR-005 must try peer
  authentication; the dev cluster uses `trust`.
- **Timestamps:** Postmodern returns `timestamptz` as an integer unless the `local-time` readers are loaded.
- **Common Lisp formatter** and **TypeScript test runner:** choose them with the first real code.
- **Check gate policy:** write it with CHR-003, which adds the gate.
