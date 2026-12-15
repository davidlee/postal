# Notes SL-001: Harness wake spikes

Durable per-slice scratchpad — tracked in git. The place to lift anything from a
disposable phase sheet (`.doctrine/state/.../phase-NN.md`) that must survive
`rm -rf` before the slice close-out audit harvests it.

## 2026-12-15 — research round

- `research/research.md` (gitignored) written: four quotient `research` delegates (governance, Claude,
  Codex, pi), ~$0.16 total, 66 requests; load-bearing claims verified (✓) against staged sources.
- Sources staged under `research/src/` because delegates see only postal's root: installed pi docs,
  Codex `--help`/schema/strings, Codex source at `rust-v0.177.3`, Claude docs fetched 2026-12-15.
  Delegates have network (curl to code.claude.com and GitHub worked).
- Headline findings that shape design (details and ✓ marks in research.md):
  - Claude has two idle-wake paths outside scope: the `asyncRewake` hook and the cross-session
    inbox socket (`CLAUDE_CODE_MESSAGING_SOCKET`, own-child posts; message line format undocumented).
    Adding them to probe 2 is a scope decision for `/design`.
  - Codex's queue watcher runs in the `--no-daemon` embedded server (10 s poll) but skips
    `Interrupted` threads. Seccomp denies `connect()` in the shell sandbox; MCP servers run unsandboxed.
  - All three harnesses now expose an interrupt event (Claude `Interrupt` hook 2.1.335+, Codex
    `Interrupt`, pi `agent_settled.aborted`): CON-001 revision candidate after probing.
  - pi extensions re-instantiate on `/new`/`/resume`/`/fork`: the socket is per extension instance,
    the identity is per launch (DEC-001).
- Governance: brief Q23 says avoid `--resume`; slice probe 3 tests with and without. CHR-001's
  "identity in the end hook" has no probe.

## 2026-12-15 — design triage (explore.triage)

- **Constraining governance:** DEC-001 (socket per launch = identity), CON-001 (no reliance on end
  events; idle ≠ awaiting approval), CHR-001 (done list), RV-001 F-4/F-5/F-9/F-11, zmux CON-003
  (hand checks → EVD). No ADR/POL/STD/SPEC.
- **Open questions (shaping):** Claude probe candidates and order (scope add: inbox socket,
  `asyncRewake`); stub broker runtime and wire format; Codex `--resume` treatment; jpi socket bind
  method; probe-5 coverage (end-hook identity, interrupt events); real-account use for Claude;
  EVD granularity.
- **Risks:** Claude inbox line format undocumented (may need reverse-engineering, or prove
  unusable); channel dev flag needs an interactive confirmation; Codex 10 s poll latency and
  `Interrupted` skip; probes on the real Claude account touch real config and quota.
- **Assumptions:** source-level findings in research.md hold at runtime on this host; a scratch
  jpi via `makeJailedAgent { extraOptions }` builds without editing `jailed-agents.nix`.
- **Shaping decisions so far:** none locked.

## 2026-12-15 — design drafted

- `design.md` sections 1-9 drafted through the managed design run; commits 2b5c880, e362f84.
- The user relayed three external Codex review passes as pasted text and screenshots. They are
  integrated, but they are not on a review ledger and not recorded in the run.
- The last pass (e362f84) has not been re-read by the user or Codex. It includes two additions
  beyond that review: Esc is probed in CON-001's own cases (streamed response, approval dialog),
  and `spikes/reach.ts` for the reachability checks.
- Surprise: Node's `server.close()` leaves accepted connections able to send (reported by the
  reviewer, host Node 26), so the stub broker destroys them on `close`.
- User steer on the stubs: cheapest option, agent decides.
- No code yet, so no test or gate run.

## 2026-12-15 — design reviewed

- Review pass RV-002: a cold read by Claude Opus 5.5 raised six findings. All are integrated.
- The user skimmed the design, accepted it, and declined a further Codex pass.
- **What a further pass would probe:** nothing that text can settle. The open doubts are runtime
  facts (inbox format, Codex switch timing, `devEnv.mounts` under `jpi`), and the trials test them.
- The user chose `~/.local/state/postal-spikes` for scratch homes and raw logs (replaces the
  location in inq-7). It will hold live credentials until the design section 7 cleanup.
- Claude Code 2.1.346's Bash tool refuses a foreground `sleep`; `timeout N tail -f /dev/null` runs.

## 2026-12-15 — planned

- Two light phases: build the probe kit, then run the trials (`plan.md`). The user chose this shape.
- Planning found that postal's `flake.nix` already exists, and that a committed probe mount would
  stop every postal jail from starting. The design was reopened, corrected (RV-003) and relocked.
- Unverified, check before the first pi trial: `POSTAL_PROBE_SOCKDIR` passes through `zmx-new`.

## Harvest
<!-- single-copy: updated in place each harvest; ids only, never restated content -->
fresh-as-of: 2026-12-15 · planned, PHASE-01 not started · the commit that adds plan.toml

### Produced
- SL-001 research round, scope, locked design and two-phase plan. Reviews RV-002 and RV-003, both concluded.
- Nothing minted: the inquiry's answers shape throwaway probes and live in the design run.

### Learned
- Harness wake facts are in `research/research.md` (local, gitignored). They become EVDs when the probes run.

### Open
- CHR-001 — the questions this slice's probes answer.
- CON-001 — may narrow after the interrupt probes; DEC-001 — needs the conversation-switch results.
- RV-001 F-9 — Claude fallback decision, due only if every idle-wake path fails.
- CHR-002 — waits on this slice. RSK-001, RSK-002 — carried.
