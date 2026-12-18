# Review RV-030 — reconciliation of SL-004

Adversarial-review ledger. Structured findings live in the sister
ledger toml; this prose companion carries the reviewer's framing.

## Brief

Mode: **conformance** (post-implementation, self-audit). Surface: the primary checkout of postal at a2204eb (not
dispatched; no candidate branch), plus `~/flakes` at e3f68367/806b297c/932a9dc8 and the host homes for the cross-repo parts.

Lines of attack:

1. **Design vs code.** Every listing and rule in `design.md` §2-§5 against the shipped files: `launcher/postal-run`,
   `launcher/postal-launch{,.ts}`, `shell/postal.zsh`, `harness/*`, `~/flakes/agents/postal-launch.nix` and its wiring.
2. **Commitment ledger.** Each `[[variance]]` (C-19, C-28, C-29, C-34, C-36, C-43, C-56): an `intent` variance means the
   locked design no longer tells the truth and needs reconciling; a `realisation` variance means the design's listing differs
   from the shipped text.
3. **Mechanical conformance.** `doctrine slice conformance 4`: undeclared and undelivered paths.
4. **Behaviour on the real broker.** PHASE-08 VH 1-6 results and "observed beyond the list" (notes.md) against the invariants
   of design §1, especially the lifetime invariant (the session's process ends when the harness does).
5. **Governance.** DEC-013/014/015 against what was built; ADR-002, POL-001 (gate budget 30 s).
6. **Deferred work.** Every "left for later" and "Open" item has an owned home.

Invariants held: one implementation of the contract (DEC-013); a failure never stops a harness or a jail; a nested start
never registers; the gate is green within budget; ~/flakes `just test` green.

Evidence run in this pass: `just gate` green, 18 s of 30 (2026-12-19); `doctrine slice conformance 4`.

## Synthesis

**Closure story.** SL-004 delivered what its summary promised. Every interactive Claude Code, Codex and pi start, jailed or
not, becomes a live launch with a reachable socket. A nested start registers nothing. Failures and declines never stop a
harness or a jail. PHASE-08 proved VH 1-6 on the real broker, and both negative controls from RV-026 F-4 failed as
required. postal's gate is green in 18 s of its 30 s budget (POL-001). ~/flakes `just test` was green at 8e63ad70, with
`checks.postal-launch` and the darwin and Linux assertions in `checks.factories`. Mechanical conformance is clean apart from
F-4 and the F-5 noise. The code holds DEC-013's split: one implementation of the contract in `launcher/postal-launch.ts`,
moved and not copied, and a POSIX sh runner that execs the harness and never evals what it reads.

No code finding was raised. Every finding is about the record: the design or a decision says something the build no
longer does. The one with weight is **F-1**. Design §1's lifetime invariant (the session's process ends when the harness
does) is true only for starts that open their own zmx session. A start typed in an existing zmx shell runs in place. Its
launch outlives the harness until the shell exits, and a re-start in that shell replaces the run. Nothing in this slice
reads launches but the broker's table, so the cost today is a misleading row. Step 4 delivers mail to runs, so it must not
inherit the invariant as written.

**Standing risks.**
- In-place starts (F-1) give a launch whose lifetime is the shell's. Step 4 decides what to do about it.
- Seven hand-merged config files in five homes can drift (DEC-015). VH 3 and 6 checked them once, on 2026-12-19.
- The host pi home's install-on-first-start went unwitnessed (C-36 variance, waived by the user). The extension's load and
  blanking were witnessed there. The install was witnessed in `agent`, `agent-research` and a fresh home.
- A one-shot jail inside a zmx session still registers a run (design §1, accepted, step 4's call).
- A registration whose stdout print failed stays in place without a harness that holds its variables (PHASE-02 choice,
  tested). This is the same outcome as negative control (a): a live row nobody answers.

**Tradeoffs consciously accepted.**
- F-5: the slice's own `.doctrine` files show as undeclared in conformance. This is tolerated as known noise.
- The intent variances C-28, C-29 and C-56 were the user's: no binary check, postal as a ~/flakes dev checkout, and an
  early push. Reconcile writes them into the design (F-2). They are not reversed.
- Home files the slice edited stay uncommitted in `~` for the user: the `agent` Claude settings.json and the pi
  settings.json in host and `agent`.

**Where to look.** Route: zsh `claude` → `zmx-new` → `launcher/postal-run` → `launcher/postal-launch` (shim) →
`postal-launch.ts` `register` (steps 1-4) → stdout → runner exports → exec harness. Jailed: `~/flakes/agents/postal-launch.nix`
`add-runtime` snippet → `--ro-bind-try <launch dir> /run/postal` + `--setenv`. Key behaviour: step 1's nested-start test,
`environment["POSTAL_SOCKET"] !== undefined` in `messagingRuntimeDirectory`, is why postal-run must not touch the
environment before calling postal-launch. `tests/run.test.ts` "gives postal-launch its environment unchanged, a blank
POSTAL_SOCKET included" and VH 3's nested `postal-run claude env` bear on it. Sources: `doctrine knowledge show DEC-013`
(the split, needs revision per F-6), `doctrine knowledge show DEC-014` (jail registration),
`doctrine knowledge show DEC-015` (hand-merged homes).

## Reconciliation Brief

### Per-slice (direct edit)
- **F-1 → design.md §1.** "What then holds the session's pid": add a third case. Inside an existing zmx session, zmx-new
  runs the runner-wrapped command in place, so the session's process is the user's shell. State the lifetime invariant
  for starts that open their own session. "Accepted limits": add that an in-place launch is retired when the shell exits,
  and that a re-start in that shell re-registers under the same launch ID with a new run. §6 "Left for later": step 4
  accounts for in-place launches before delivering mail to a run. Record against C-54 (quote immutable).
- **F-2 → design.md §4 and §6.** §4 "~/flakes" checks: a Linux home's `home.packages` holds `postal-launcher` (no bin/
  check, C-28/C-56). §4 "Order of work": postal pushed at PHASE-06 entry (d883e00) with consent, locked by
  `chore: bump postal to d883e00`. postal is a ~/flakes `bin/dev-checkouts` input, so `bin/upgrade` pushes and re-locks
  it (C-29). §6 "~/flakes host evaluation": same wording as the §4 checks.
- **F-3 → design.md §2, §3, §5 listings.** postal-run `socket='' run=''`. Module `postal_socket=''' postal_run='''
  postal_dir='''` (SC1007, C-19). pi extension as shipped in `harness/pi/postal.ts` (C-34). §3 Wiring: `postalHarness` is
  asserted at evaluation against `[a-z][a-z0-9-]*` (~/flakes e3f68367, RV-029 F-1).
- **F-4 → selector registry (load-bearing), design.md mirror.** `doctrine slice selector rm 4 eslint.config.js`.
  `doctrine slice selector add 4 docs/development.md` (design-target). Mirror: §2 "the lint configuration" → `biome.json`
  (ESLint reads tsconfig through projectService). §6 postal code-impact: drop `eslint.config.js` from the config row and
  add a `docs/development.md` row. Re-run `doctrine slice conformance 4`: undelivered is empty, and undeclared holds only
  the F-5 rows.

### Governance/spec (REV)
- **F-6 → DEC-013, REV modify.** Contract "declined": "not under zmx, no runtime directory by the broker's rule
  (POSTAL_RUNTIME_DIR, else XDG_RUNTIME_DIR/postal), or POSTAL_SOCKET set". Consequences: "tests/launcher.ts loses its
  exec" → "the stub moves to launcher/postal-launch.ts without its exec".

### Not for reconcile
- F-5: tolerated (no write).
- F-7: done as follow-up, ~/flakes CHR-036 (0ffba1da). notes.md "Open" line is updated at harvest.

## Reconciliation Outcome

### Direct edits applied
- design.md §1: a third case under "What then holds the session's pid" (in-place start: the shell is the session's process);
  the lifetime invariant stated for starts that open their own session; a new accepted limit (F-1).
- design.md §6 "Left for later": step 4 accounts for in-place launches before delivering mail to a run (F-1).
- design.md §4: checks in `checks.factories`, evaluation only, no bin/ check (C-28/C-56). "Order of work": pushed at PHASE-06,
  lock `chore: bump postal to d883e00`, postal a `~/flakes` dev checkout (C-29). §6 host evaluation matches (F-2).
- design.md §2 postal-run listing `socket='' run=''`; §3 module listing `'''` with an SC1007 note (C-19); §3 Wiring: the
  `postalHarness` evaluation assertion (RV-029 F-1); §5 pi extension as shipped, with the reason (C-34) (F-3).
- Selector registry: `slice selector rm 4 eslint.config.js`; `slice selector add 4 --intent design-target docs/development.md`.
  Mirror: §2 names `tsconfig.json` and `biome.json` (ESLint follows tsconfig); §6 code-impact drops `eslint.config.js`, adds
  `docs/development.md`. `doctrine slice conformance 4`: undelivered 0, undeclared only the three F-5 rows (F-4).
- design.md is now ahead of its locked run (revision 44). `design adopt` refuses on a locked run and says that at reconcile the
  document is edited directly. That is what was done.

### Governance
- DEC-013 amended in place with `doctrine knowledge edit` (body and consequences), since a DEC cannot be a REV target (F-6).
  REV-001 (`reconcile-sl-004`) was opened for it and abandoned with no rows; the narrative is in revision-001.md.

### Withdrawn / tolerated / follow-up
- F-5: tolerated: the slice's own `.doctrine` files in conformance's undeclared cell.
- F-7: follow-up, ~/flakes CHR-036 (0ffba1da).

Reconcile pass complete; handoff to /close.
