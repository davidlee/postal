# Notes SL-004: Real launchers register launches

Durable per-slice scratchpad — tracked in git. The place to lift anything from a
disposable phase sheet (`.doctrine/state/.../phase-NN.md`) that must survive
`rm -rf` before the slice close-out audit harvests it.

## Harvest
<!-- single-copy: updated in place each harvest; ids only, never restated content -->
fresh-as-of: 2026-12-19 · done · RV-030 reconciled (design §1-§6, selectors, DEC-013); REV-001 abandoned (DEC not a REV target); closed

### Produced
- research.md (gitignored, `research/`) — governance and code map across postal, ~/flakes, zmux
- DEC-013 — postal-launch reports, postal-run execs (amended: env order, silent decline)
- DEC-014 — jail registration in add-runtime at /run/postal; warn when missing
- DEC-015 — harness config ships in harness/, installed into homes (amended: 7 files, 5 homes)
- inq-2, inq-3, inq-6, inq-7, inq-8, inq-9 — slice-local answers held in the design run (`doctrine design show SL-004`)
- IMP-001 closed as promoted to this slice
- plan.toml, plan.md, commitment-ledger.toml — 8 phases; RV-026 F-1→PHASE-02/EX-5, F-2→PHASE-06/EX-3, F-3→PHASE-05/EX-3, F-4→PHASE-08/EX-2
- RV-027 (commitments), RV-028 (sequencing) — plan review ledgers, done: every finding verified
- design.md — sections 1-6 drafted; RV-026 findings F-1..F-8 integrated
- PHASE-01 — `launcher/postal-run`, `tests/run.test.ts`, shellcheck in flake tools, gate part `lint-sh`. Runner text differs from
  design §2 in one spot: `socket='' run=''` (shellcheck SC1007), same behaviour. VA-1 controls observed failing (phase sheet)
- PHASE-02 — `launcher/postal-launch.ts` (moved, `register`/`main`), shim `launcher/postal-launch`, tests through `postal-run`.
  Choices beyond the design: `HARNESS [--jail-path DIR]` parsed in that order only; values and socket lengths checked before
  step 3; the foreign-/proc case runs the program as the session's own command (a fake /proc cannot hold a grandchild's pid);
  stdout `/dev/full` proves "prints after the registration" (a registration whose print failed stays)
- PHASE-03 — `harness/{claude,codex,pi}`, `shell/postal.zsh`, `tests/blanking.test.ts`, package.json pi keys; zsh in flake
  tools; `lint-sh` runs `zsh -n`. Claude/Codex fragments and the zsh file match the design exactly (VA-1); `harness/pi/postal.ts`
  differs for eslint (`declare global` for the type assertion, a comment in the empty function): ledger C-34 `realisation`
  variance. A harness started by a zsh function inherits `ZMX_NEW_RUNNER`, so its agent's shells carry it: under postal that
  runner declines at step 1 (blank `POSTAL_SOCKET`), so it is benign. Gate green 17 s
- PHASE-04 — `flake.nix` `postal-launcher` (Linux only, design §4 text verbatim), `docs/install.md`, the Codex `env_vars` line,
  two lines in `docs/development.md`. VA-1 held, control observed; no Node warning from the store `.ts` without a `package.json`.
  The guide adds per-home config paths and the `--override-input` note until the push. Gate green 17 s
- PHASE-05 — in `~/flakes` (88770d0f): `agents/postal-launch.nix`, `postalHarness` on `makeJailedAgent` and the maker defaults,
  `agents/postal-launch-test.nix` (`checks.postal-launch`, in `just test`), fixture fakes for codex and eca, README section,
  ~/flakes REV-024 (SPEC-003 rows). Module differs from the design in one line for shellcheck SC1007: ledger C-19 variance.
  VA-2 controls observed failing. `just test` green after fixing a stale orrery expectation in `bin/dev-checkouts-test`
  (e61b939f, at the user's request); jail tests without a stub now print the DEC-014 warning, results unchanged
- RV-029 — PHASE-05 code review, done: F-1 `postalHarness` asserted at evaluation (`[a-z][a-z0-9-]*`, as `homeName`), F-2 test
  states expected harness labels; both fixed in ~/flakes e3f68367. ~/flakes memory `mem.fact.jail-nix.add-runtime-shellcheck`

- PHASE-06 — postal pushed (origin/main d883e00, user confirmed). `~/flakes` 806b297c: `postal` input, `overlays/postal.nix`,
  `homeModule` wiring, `utils` on Linux, four `checks.factories` assertions, postal in `bin/dev-checkouts` (+ its test);
  932a9dc8 `chore: bump postal to d883e00` (lock only). User decisions: no binary check; postal as a dev checkout (ledger
  variances C-28, C-56, C-29; EX-3/VA-1 amended, d883e00). VA-2 control observed failing. `just test` green. `docs/install.md`
  step 1 updated. Also committed for the user: ~ f7c9f6c2 `chore: lock emacs-overlay fb7b706` (EN-3)

- PHASE-07 — `just home-switch` (gen 935): postal-launch/postal-run on PATH, postal.zsh's `claude`/`codex`/`pi` in new shells;
  dev-env jails' inner launchers run postal-launch. Hook + table merged into host and `agent` Claude/Codex files (additions only;
  backups `*.pre-postal-2026-12-18` beside each). `~` b36e1b0e functions.zsh. `agent`'s `.claude/settings.json` is tracked in `~`
  and left uncommitted (EX-3). `docs/install.md` corrected to the steps taken

- PHASE-08 — VH 1-6 pass on the real broker, both RV-026 F-4 controls observed failing; results under "Verification by hand".
  Pins (d883e00) written in host, `agent`, `agent-research` and a one-off fresh home (removed). Ledger variance on C-36: the host's
  first start after the pin went unobserved (user: skip the re-run). install.md pin step corrected (EX-6). Gates: postal `just
  gate` 18 s, `~/flakes` `just test` green at 8e63ad70. Home files left modified in `~` for the user: host and `agent` pi
  `settings.json`, `agent` Claude `settings.json`

- RV-030 — audit (reconciliation facet), done: F-1 design §1 lifetime invariant holds only for starts that open their own
  session (in-place starts); F-2 §4/§6 vs C-28/C-29/C-56; F-3 listings vs shipped text; F-4 selectors (eslint.config.js,
  docs/development.md); F-6 DEC-013 stale. All design-wrong → its Reconciliation Brief. F-5 tolerated; F-7 → ~/flakes CHR-036

### Learned
- dev-env jail launchers are a chain: `jcl`/`jcx`/`jpi` → zmx-new → `*-direct` → outer `jailed-<h>` (gateway checks) → inner
  `jailed-<h>`, which holds the `postal-launch`/`/run/postal` lines (`jailed-pi-research` holds them directly). Grep the inner one
- `~/.local/share/jail.nix/home/agent/.claude/settings.json` is tracked in `~`; host Claude/Codex and `agent` Codex files are not
- EVD-032 — real `zmx list` (zmx 1.0.2) matches the launcher's parser
- EVD-031 — pi gives a tool call its conversation ID (CHR-008, same session)
- EVD-033 — pi installs a git package with npm install --omit=dev
- mem.fact.postal.launch-lifetime-in-place — a start inside a zmx shell runs in place; its launch lives until the shell exits
- mem.pattern.postal.inspect-jailed-harness-from-host — /proc/<pid>/{environ,root,mountinfo} for VH checks

### Open
- postal push — done at PHASE-06/EN-2 (d883e00). Later pushes now go through `~/flakes` `bin/upgrade`, which pushes every dev checkout, postal included
- step 4 — Codex env_vars for the postal MCP server (inq-6)
- ~/flakes CHR-036 — remove hcom packages and the hcom-run path (inq-7; minted by RV-030 F-7, 0ffba1da)
- IMP-002 — one command to bump pi git pins across homes (inq-9)
- RV-026 — done 2026-12-18: F-1..F-4 verified against the authored phases (cc440fa). The phase criteria still have to be met in execution
- pi git-pin install with postal devDependencies — closed at planning by EVD-033 (npm install --omit=dev); the real pin from GitHub is observed in PHASE-08/EX-4 and EX-5

## Further review passes

After RV-026 (2026-12-18), recommendation: no further design pass. Three rounds covered the shim and test PATH, the
host overlay on Linux and darwin, the jail wiring through the production makers, fail-open before bwrap, DEC-014's warning,
and the VH checks. Every blocker and major is verified. A further pass would probe what prose review cannot settle:
the pi git-pin install with postal's devDependencies (design §5), real `/proc/<pid>/environ` handoffs, and Codex's
acceptance of the config fragment. Those are checked first in implementation and by VH 1-6, not by another reading.

## Verification by hand (VH)

Accepted by the user with inq-8 (2026-12-18); amended after the sufficiency review (DEC-013 silent decline, runtime directory).
Run the broker on the real runtime directory: `just run "$XDG_RUNTIME_DIR/postal"`. `just run` takes a directory and sets
`POSTAL_RUNTIME_DIR` (`justfile:136-139`); any other directory sees no launches. "Live launch" means the broker's launches table
(psql) or its log, until step 4 brings postal queues. Record results here.

Each launch check reads what the harness itself received, not only the broker's row, which exists before any variable is exported.
"Received" means `/proc/<harness pid>/environ` on the host: the environment the harness started with, before any extension blanks it.

1. `jcl`, `jcx`, `jpi`, and `jailed-pi-research` started in a zmx session, each appear as a live `jailed` launch with the right harness.
   The harness received `POSTAL_SOCKET=/run/postal/postal.sock` and the `POSTAL_RUN` of the fresh registration file. Inside each jail,
   `/run/postal` holds only that launch's socket, and a connection to it succeeds.
2. The zsh `claude`, `codex` and `pi` each appear as a live `unjailed` launch. The harness received the launch's host socket path as
   `POSTAL_SOCKET` and the registration's `run` as `POSTAL_RUN`, and a connection to that socket succeeds.
3. In each of the seven, on the first start after the config and the pi pin are installed, the agent's shell has `POSTAL_SOCKET` set and empty
   (`[ "${POSTAL_SOCKET+set}" = set ] && [ -z "$POSTAL_SOCKET" ]`).
   - In the three unjailed launches, `ZMX_SESSION` is set too. Then `postal-run claude env` prints no `POSTAL_` variable, and the
     launch's registration file still holds the outer harness's `run`. That stands in for a nested harness: zmx-new gives an agent's
     shell, which has no terminal, no runner at all.
   - In the four jails, nothing can register: there is no `ZMX_SESSION` and no postal command inside a jail. The blank variable is
     what step 4's tools will read.
   - The case where the outer harness's own registration failed needs no item of its own: blanking is static config (DEC-015), the
     same whether the outer harness registered or not.
4. With no broker running, a harness still starts, with both variables. When the broker then starts, it picks up the launch.
5. With `postal-launch` off the PATH, a jail warns, inside zmx or not. A jail built with `postalHarness = null` is silent.
6. With the Codex fragment installed, Codex starts without config errors. Nothing parses Codex config automatically.

### Results, 2026-12-19 (PHASE-08)

Broker: `just run "$XDG_RUNTIME_DIR/postal"`, dev database `postal`. "Received" was read from `/proc/<harness pid>/environ` on the
host; jail-side facts through `/proc/<harness pid>/{root,mountinfo}`; connections with `socat` to the socket (jailed: through
`/proc/<pid>/root`). Each launch was matched to its registration and broker row by `run`. Details: PHASE-08 phase sheet F1-F20.

1. **Pass.** `jcl`, `jcx`, `jpi`, `jailed-pi-research`, each `zmx-new`'d into its own session: live `jailed` row with the right
   harness; harness received `POSTAL_SOCKET=/run/postal/postal.sock` and the registration's run; `/run/postal` held only
   `postal.sock`, mounted `ro`; connect succeeded. Each launch was retired when its harness exited (session process = outer bwrap).
2. **Pass.** zsh `claude`, `codex`, `pi`: live `unjailed` row; received `…/launches/<id>/postal.sock` and the registration's run;
   connect succeeded; retired when the harness exited.
3. **Pass**, all seven: `POSTAL_SOCKET` set and empty in the agent's shell (checked with the harness's `!` escape). Unjailed: nested
   `postal-run claude env` printed no `POSTAL_` variable and the registration kept the outer run. pi: each home's first start after
   the pin installed postal at d883e00 (no `node_modules`) with no warning and `pi list` showed the pin, except the host, where an
   unobserved start came first (ledger variance on C-36). One fresh jail home holding only the pin: same result (EX-5).
4. **Pass**, unjailed and jailed: started with no broker, both variables received; after the broker started, rows appeared, the
   socket connected, and in the same running jail `/run/postal` was `ro` and held only `postal.sock`.
5. **Pass.** `postal-launch` off PATH: `postal: postal-launch not found; no messaging` outside and inside zmx, jail started. A
   one-off jail with `postalHarness = null`: silent.
6. **Pass.** Codex started without config errors, host and `agent`.

Negative controls (RV-026 F-4), both observed failing: (a) a runner that calls `postal-launch` and exports nothing, and a `jcl` with
a `postal-launch` wrapper first on PATH (real one, stdout discarded, exit 1): each had a live row and received neither variable, so
failed 1-2 at the received check; (b) `jailed-pi-research` in the unpinned `agent-research` home: `POSTAL_SOCKET` kept the received
path, failing 3.

Observed beyond the list: a harness started inside an existing zmx shell runs in place (zmx-new), so the session's process is that
shell. Its launch stays live after the harness exits and is retired when the shell exits. "Harness exits → launch retired" holds
for starts that open their own session. Registrations of processes already gone were dropped by the broker at start.
