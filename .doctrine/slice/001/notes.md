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

## 2026-12-15 — PHASE-01: probe kit built (77fce58)

`node --test spikes/`: 9 pass, 0 fail. A one-off `tsc --strict` run (borrowed compiler) was clean. The
repo has no linter, and `doctrine check gate` cannot run: the `justfile` has no `gate` recipe.
`flake.nix`, `~/.claude`, `~/.codex` and `~/.local/state/postal-spikes` were not touched.

**EX-2, hand run against a live broker, no logins** (temp root; log trimmed to `conn dir line`):

```
hook-log    1 in  hello claude hook        → event SessionStart; state file holds the session id; exit 0
hook-log    2 in  hello codex hook         → event Stop; exit 0
rewake      3 in  hello claude hook-wake   → armed {"by":"Stop","pid":1911886}
rewake      3 out wake 1fdb1251            → result "rewake by Stop, exit 2"; stderr "[postal:1fdb1251] ping"
stop-block  5 in  hello claude hook-wake   → armed; wake 8ca6f99e → {"decision":"block","reason":"[postal:8ca6f99e] ping"}
inbox       7 in  hello claude mcp         → wake 416e0198 → result ok "posted, auth=sent" (fake inbox got both lines)
inbox-unset 8 in  hello claude mcp         → result ok:false "CLAUDE_CODE_MESSAGING_SOCKET is not set"
channel     9 in  hello claude mcp         → wake 0b532d37 → notifications/claude/channel on stdout
codex      10 in  hello codex mcp          → wake 25530073 → queue_invoked → result ok:false, "exit":1
pi         11 in  hello pi extension       → idle wake 424b0e83: before_agent_start custom, context request 1
pi         11 out wake fb25f192 (busy)     → steer: first seen in context request 2
pi         12 in  hello pi extension       → after new_session: reason "new", new session id; wake 00226109 ran a turn
```

Both waiting modes also exit 0 at their deadline, and `stop-block` exits 0 at once when
`stop_hook_active` is true.

**What that does and does not show:**

- Real pi 1.10.0 on the host ran the extension in RPC mode, with a fake local model. It is not the
  `jpi` trial.
- The real `codex queue` ran, and failed as expected because the thread id was made up. Codex accepted the
  generated `config.toml` under `--strict-config`, but no hook has been fired by Codex yet.
- Claude itself never ran. The inbox test posted to a fake socket.

**EX-3, `reach.ts`:** live socket `connected, hello sent`, exit 0; missing socket `error ENOENT`,
exit 10; a listener that never accepts, exit 11 (`spikes/reach.test.ts` covers all three).

**Differences from the design text, none of which change what a trial proves:**

- `spikes/mcp.ts` is an extra file: the MCP server code that both stubs share.
- `reach.ts` exits 0 only when the broker closes its end in reply. The kernel completes `connect()` on
  a listening socket that never accepts, so a bare connect would report success.
- `connect` and `lines` in `wire.ts` take an optional error callback, and `close` returns a promise.
- The waiting hook modes take `--wait <seconds>`, set just under each hook's `timeout`.
- The broker also logs `malformed` and `error` lines.

**For the trials:** in Claude variant (b), a turn started by hand leaves the previous waiter alive, so
check `ls` before each wake. The README says so.

## 2026-12-15 — PHASE-02: trials done

Versions: pi 1.10.0, codex-cli 0.177.3, Claude Code 2.1.346. Times are UTC. The evidence records (EVDs) are
written from this section; the index is at its end. Row numbers are from the design section 7 table. The raw log is
`~/.local/state/postal-spikes/run/broker.log.jsonl`.

### pi, under `jpi` (rows 6, 9, 10): complete

`flake.nix` is reverted (empty diff), and a postal jail starts without the probe variable. `zmx attach` passes
`POSTAL_PROBE_SOCKDIR` through. The first launch was void: that shell still had the `jpi` built before the edit.

| check | launch, wake | result |
|---|---|---|
| idle wake, `followUp` | pi-1, `f940b75a` | Works. Sent 03:39:56.885; `before_agent_start` with `messageType: custom` and the marker at .886; settled at 57.684. |
| busy, `followUp` | pi-1, `0d854440` | Sent during `sleep 31`. First in model request 4, after both commands and the reply. The command was undisturbed. |
| busy, `steer` | pi-2, `9b5a6de0` | Sent during `sleep 32`. First in request 2, before the second command. The command was undisturbed. |
| wake after `/resume` | pi-3, `27c9b356` | Works: a new turn in the resumed conversation, on the same socket. |
| `/new`, `/resume`, `/fork` | pi-3, conns 5, 8-12 | `session_shutdown` with the reason, then a new `hello` with the new id within 0.1 s. No prompt was needed. |
| Esc, streamed response | pi-3, 03:45:04 | `turn_end` `outcome: aborted`, then `agent_settled` `aborted: true`. The next turn came 94 s later and settled normally. |
| Esc, tool call | pi-3, 03:46:59 | The same; the next turn came 138 s later. The session file agrees (`stopReason: aborted`). |
| reach from pi's shell | pi-3, conn 6 | Exit 0 at 03:44:37. Host controls at 03:44:05 and 03:44:38, exit 0. |

Not recorded: whether pi ever shows an approval dialog. The user did not say, and none is in the log.

### Codex, on the host, scratch `CODEX_HOME` (rows 5, 8, 11)

**Config in effect.** `$HOME` is a git repository. In `$SCRATCH/work` Codex therefore took `$HOME` as the project
root and read the real `~/.codex/config.toml` as project config. That turned on sandbox network access, automatic
approval review and the memory feature. This holds for codex-1 and codex-3. `spikes/trial.sh` now starts in
`$SCRATCH/clean`, its own repo, where only the `postal` MCP server is listed and memories are off.

| run (codex-1, idle unless noted) | marker | queue command to new turn |
|---|---|---|
| primary: stub, no daemon | `22a33c3b` | works, 8.3 s (03:57:36.253 to 03:57:44.524) |
| baseline: host shell | `manual-1` | works, 9.1 s |
| (ii) host shell, `--resume` | `manual-2` | works, 1.9 s, exit 0. "Warning: message was queued, but could not resume thread …: start a local daemon or specify a server with --remote" |
| busy | `2dcecd80` | Queued until the turn ended (04:00:11.845), then a new turn at 04:00:12.054. The command was undisturbed. |
| interrupted | `2fbb1bd0` | **No turn** in the 75 s watched, though the queue command exited 0. After the user's next turn ended (04:03:09.529) it got its own turn at 04:03:09.818. |
| (i) stub, daemon running | `a37f4303` | works, 10.0 s. The hooks reported on codex-1's socket, so the `--no-daemon` TUI ran it. |

**Boundaries (codex-3):**

- **End identity.** `Stop` carried the same session and turn id as `UserPromptSubmit` in every turn, including after `/new` and `/resume`.
- **Esc** during a streamed response (04:18:05.551) and during a command (04:20:06.187): `Interrupt` fired within
  10 ms of the transcript's `turn_aborted`, with the right session and turn id. No `Stop` fired in the 100 s and
  86 s before the next prompt. Normal control turns did log `Stop`.
- **Switches are reported late.** `/new` at 04:22:29: `SessionStart` (`startup`) came only with the next prompt, at
  04:23:56. After `/resume`, `SessionStart` (`resume`) also came with the prompt, at 04:24:27. The old thread's
  `SessionEnd` (`other`) came 60 s after the switch.
- **One stub process per thread.** A new MCP child connected at the moment of each switch (04:22:29, 04:24:10), well
  before any hook. The old one stayed connected for 60 s. It does not know its thread id.
- **Codex runs threads of its own in the same session.** At 04:17:49 a memory-consolidation thread fired
  `SessionStart` (`startup`) and `UserPromptSubmit` on the launch socket, and replaced the thread id that
  `hook.ts` had saved. Its payload differed: `transcript_path` null, `cwd` under `memories_v2`, `permission_mode`
  `bypassPermissions`. An adapter that trusts the latest `SessionStart` would send mail to the wrong thread.

**Sandbox reachability (codex-3):** `workspace-write` **with network access on**, in session: exit 0 at 04:17:51,
host controls at 04:17:48 and 04:17:53 exit 0. With `codex sandbox` run directly: network on, exit 0; network off,
`EPERM`, exit 10; host control afterwards, exit 0. So the research's CX9 (the sandbox denies `connect`) holds only with network access off.

**Hook trust.** Codex asked at startup. The binary's wording: "Hooks need review. Hooks can run outside the sandbox
after you trust them", with choices including "Trust all and continue" and "Continue without trusting (hooks won't
run)". The answer is stored as a hash per hook in the scratch `config.toml`.

**Void:** codex-2. It was started without the scratch variables, so it ran on the real Codex home, in another repo, with no probe hooks.

**Clean-config session (codex-4), driven by the agent through zmx; network off, approvals `on-request`, reviewer `user`:**

- **Idle wake:** `9791ef10` works, 9.0 s (queued 04:34:34.257, new turn with the marker 04:34:43.306). No daemon.
- **Esc on an approval dialog** (04:35:04.361): `Interrupt` at 04:35:04.457 with the right session and turn id;
  `turn_aborted` at .461. The command did not run. No `Stop` in the 92 s watched. The control turn logged `Stop` at 04:36:41.360.
- **Sandbox reach, in session, network off:** `EPERM`, exit 10 (turn 04:36:37 to 04:36:41). Host controls at 04:36:36 and 04:36:42, exit 0.

### Claude, on the host, scratch `CLAUDE_CONFIG_DIR` (rows 1-4, 7)

Haiku 5.5, personal account. The agent drove every session through zmx; the user waived watching (VH-1).
The records hold the results: EVD-007 (inbox), EVD-008 (`asyncRewake`), EVD-009 (boundaries), EVD-010 (channel).

- Variants (a), (b) and (c) work, so (d) was not run and row 4 gets no record.
- For the same reason the Claude fallback decision (RV-001 F-9) is not due.
- The user leans to the inbox socket for Claude, and would accept the channel's startup warning if the channel is better in
  an important way. Comparison: the channel gives clean framing and metadata attributes; the inbox needs no flag or warning,
  but labels all mail as from another Claude session. This is for the adapter design to settle.
- `Interrupt` fired for all three Esc cases. CON-001 cites zmux EVD-014, which saw no event in 2.1.310.

### Evidence index

| design row | record |
|---|---|
| 1, 2, 3 | EVD-007, EVD-008, EVD-010 |
| 4 | none: (d) not run |
| 5, 6 | EVD-001, EVD-002 |
| 7, 8, 9 | EVD-009, EVD-003, EVD-004 |
| 10, 11 | EVD-005, EVD-006 |

### Cleanup

- Both scratch homes are logged out. The real Claude credentials are unchanged. `flake.nix` has no diff.
- **The scratch directory is kept**, against EX-5 and VA-2, by the user's instruction not to delete what may help the design.
  The user agreed to this exception on 2026-12-15.
- VH-1: the user agreed with the verdicts of EVD-001 to EVD-010, and waived watching the Claude trials.
- The useful part is copied to `research/raw/trials/` (local, gitignored, 3.5 MB; see its README): the broker log with full
  hook payloads, the Claude and Codex transcripts, the `codex queue` database and the scripts that drove the sessions.
- To drive a harness TUI as an agent: start it with `env -i`, since the agent's shell exports live Claude and hcom variables;
  send the text, pause, then send Enter by itself (`helpers/drive.sh`).

## 2026-12-15 — audit (RV-004)

- The evidence records match the raw broker log. Six findings, none a blocker, all closed. The user asked for a light pass.
- Fixed here: the cleanup text in `spikes/README.md` and the `manual-2` delay in EVD-001.
- `/reconcile` applied six edits to the design, scope and selectors (RV-004, Reconciliation Outcome).

## Harvest
<!-- single-copy: updated in place each harvest; ids only, never restated content -->
fresh-as-of: 2026-12-15 · reconciled, closing · the commit that adds this line

### Produced
- SL-001 research round, scope, locked design and two-phase plan. Reviews RV-002 and RV-003, both concluded.
- PHASE-01 — the probe kit under `spikes/`, with run instructions in its README (commit 77fce58).
- PHASE-02 — all trials done; EVD-001 to EVD-010.
- Audit and reconciliation — RV-004.
- minted: CHR-003 — add a check gate recipe before production code.

### Learned
- Harness wake facts are in `research/research.md` (local, gitignored). Those the probes tested are now EVD-001 to EVD-010.

### Open
- DEC-001 — its claims are cleared on `/resume` and `/clear`, but Codex reports those only at the next prompt, and its own
  background threads report on the launch socket. The adapter design must settle this.
- CON-001 — reworded with the trial evidence; adapters must handle the interrupt report too.
- RV-001 F-9 — Claude fallback decision: not due, three idle-wake paths work.
- CHR-002 — no longer waits on the trials. RSK-001, RSK-002 — carried.
