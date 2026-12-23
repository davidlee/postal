# Notes SL-008: Rallies: a broker-owned turn between two agents, with an optional referee

Durable per-slice scratchpad — tracked in git. The place to lift anything from a
disposable phase sheet (`.doctrine/state/.../phase-NN.md`) that must survive
`rm -rf` before the slice close-out audit harvests it.

## Design triage (2026-12-22, run dr-01a29b57)

Map: `doctrine design tree SL-008` (inq-1..inq-24). Summary only; the map is the record.

- **Shaping decisions (human, 2026-12-22), to become DECs:** any agent opens (inq-2); 20 round trips, opener may lower (inq-3);
  referee = config command by name (inq-13); jail downwards only (inq-11); SL-007 first (inq-7).
- **Defaults to confirm:** referee in opener's worktree (inq-15); `POSTAL_REFEREE_<NAME>` env registry (inq-14); cap as today (inq-10).
- **Design questions:** two-step open, as ADR-001 forbids waiting on the referee in a request (inq-4); rally membership of mail (inq-5);
  close and human stop (inq-6); turn-notice wake + DEC-028 carve-out (inq-9); referee as effect then fact (inq-16); failures (inq-17);
  doctrine adapter under ADR-002 (inq-18); backstop nudge under CON-001 (inq-22); surface (inq-24).
- **Spike candidates:** continuation turn ID and cap reset (inq-20); stop-guard speed and stale turn (inq-21); RSK-004 context threshold (inq-23).
- **Risks:** RSK-001 (widened by repeated wakes; bounded by jail rule), RSK-004 (cost), ISS-004 (wrong session in ledger; binding check guards).
- **Constraining governance:** ADR-001, ADR-002, CON-001, DEC-007/022, DEC-011/012, DEC-021/036, DEC-028, DEC-029/030/042, DEC-032,
  DEC-038, DEC-040, POL-001, RSK-002; SL-007 design §3, §5, §6.

## Review passes (2026-12-22, run revision 72)

- RV-041: review of the decisions before drafting; 9 findings. Its verification was still owed at lock; verified and concluded at plan
  by pi runs, BLOCKER F-1 checked by the planner (3a9ec19).
- RV-042: adversarial review of every section as drafted (reviewer A, a separate Claude session); 33 findings, all verified,
  concluded at run revision 68.
- RV-043: the run's reviewing-stage ledger; no findings yet.

What a further pass would probe: the draft was patched finding by finding across §2–§10, so the risk now is seams between sections, not
missing mechanism. A pass should read the stop attempt (§3 `stop_attempts`, §4 tick step 3, §6 replay column, §7 rules 1–6) and the
pause (§2 rule 11, §3 `:rally-paused`, §7 Interrupts) end to end for one consistent story, check that every §3 fact appears in a §4
input row, and check that every §10 witness names something the sections define. It does not need to re-open mechanism RV-042 verified.
Worth doing before lock, and cheap: one reader, one sitting.

Human, 2026-12-22: the seam pass moves to plan review (design locked at run revision 77, review pass waived to RV-042).

Plan review (2026-12-22): RV-044 commitments (9, Opus subagent), RV-045 sequencing (32, Codex, five rounds), RV-046 seams (14, pi
runs at the human's direction in place of reviewer A); all verified and concluded. Human left the 30-minute-clock choice to the
planner: an `ack` does not restart condition c, a stop attempt does (§2/§3 over §4; plan.md readings).

## Harvest
<!-- single-copy: updated in place each harvest; ids only, never restated content -->
fresh-as-of: 2026-12-23 · audit RV-050 concluded (10 findings, all verified; brief written) · next /reconcile SL-008

### Produced
- scope (c1d774c); research artefact `research/research.md` + `raw/` (gitignored), incl. stop-hook addendum
- backlog: ISS-005, IDE-001, IDE-002, RSK-004; RSK-001 amended; doctrine IMP-538 (a267bbb59)
- DEC-043..063 (5a147aa, 37809db); RV-041 (concluded, 3a9ec19); RV-042 (37809db, d8292a9); `design.md` §1–§11 (run rev 66)
- PHASE-01: migration 0006, `core/rally.lisp` view structs, rally facts and reads, `read-inbox` notice branch, suite `:rally` (column readings in the Autonomy log)
- PHASE-03: `core/rally.lisp` part 1 (open-answer, transition rules 1–10/15, turn-pass/end/bind bodies, ask-bodies, parse-answer, notice-text, close/stop answers); IMP-007
- PHASE-04: `core/rally.lisp` part 2 (dropped-ball a/b/c, rules 11–14, rally-tick-bodies, stop-check-answer, interrupt-answer, hook-reads)
- PHASE-05: rally mail in `mail.lisp`, `decide-rally` and launch inputs in `decide.lisp`, `rally-retirement-bodies`, stamping fix
- PHASE-07: rally requests on both sockets and rally mail over the store (`store.lisp` rally reads, `read-rally-prefixes`; `broker.lisp` dispatch; no-op `:ask-referee` carry-out); guard left with `rally-show` only
- PHASE-16: `check-rallies` in `check-launches` (9b29124), `change-memoryless`, `read-live-rally-ids`, `broker/t/rally-tick-test.lisp` (:rally)
- PHASE-09: `rally-show` view (`views.lisp` `rally-show-answer`), interim guard removed, notice kinds in human views/history, nine rally tail events + `read-event-rallies` (e569642, 6bc163a)
- PHASE-10: three rally tools, `client/rally-text.ts`, notice inbox text, `postal rally show/stop`, rally rendering + filters in `cli/format.ts` (e497dd0, 57cbe78)
- PHASE-11: `client/stop-attempt.ts`, Stop/Interrupt in `readMainEvent` and the hook, settings (Stop 5 s, Interrupt 2 s), pi settle handlers (f322583); ISS-008, IMP-008
- PHASE-13: jj workspace roots in `projectAndWorktree`, jujutsu in flake (dev shell + launcher PATH), `TestHost.linkJj`/`turnNoticeWakes`, no-referee end to end + `just test-rally-e2e` (a341915)
- PHASE-08: run claims in `broker.lisp`, `broker/referee.lisp`, `read-referee-run`, `broker/t/stub-referee.lisp` fixture, `broker/t/referee-test.lisp` (:rally); flake RV-045-F-32 fixed (606499a)
- PHASE-17: `make-broker :start-thread`, the `fresh` set (read at start, left after a committed tick), `start-run-thread`, `call-with-next-broker :limits :log` with joined teardown, stub `behaviour` file, fault matrix + timer tests (ece832e, d15c8cd)
- PHASE-12: `referee/doctrine-rv.ts` + fixtures + tests in test-client, flake `postal-referee-doctrine-rv`, `just check-doctrine-contract` (8a933ff)
- PHASE-14: `TestHost.startBroker({referees})`, `TestHost.stubReferee`, RV-037 stub-referee end to end, `test-rally-e2e` runs both rally tests (319dad5); docs for rallies and referees (508b591)
- PHASE-06: `broker/process-runner.lisp` (`run-program-with-deadline`), notifier cut over, `referees` registry in `main.lisp`, per-child env in `broker-process.lisp`
- audit: RV-050 (reconciliation, 10 findings, Reconciliation Brief); CHR-011 (gate headroom, test-broker flake); in-audit fixes: VT citations (verify-vt 0 FAIL), stop refusal words "while you hold the turn" in `core/rally.lisp` (ISS-009 code half)
- plan: `plan.toml` 18 phases (order 1–7, 16, 9, 10, 11, 13, 18, 8, 17, 12, 14, 15), `plan.md`, `commitment-ledger.toml` (544 rows, 8 variances); RV-044..046

### Learned
- migration SQL comments must not contain `;`: `pomo:read-queries` splits on it
- a string `defconstant` breaks lint on reload; use `defparameter`
- broker sees turn start only; wakes exist only per delivery (research.md Thread 2)
- all three harnesses can refuse a stop and continue (research.md addendum); CON-001 still forbids relying on it alone
- RV-037 records the wrong responder (ISS-004)
- `read-inbox` builds a stranded notice for any non-`message` kind — third branch added in PHASE-01; `read-history` fixed in PHASE-09
- `tail`'s `--from/--to/--project` filter client-side (`cli/format.ts` `eventMatches`); the broker sends every event
- a git flake builds tracked files only: a new package's sources must be committed before `nix build .#…` sees them (PHASE-12, PHASE-13)
- `doctrine show` in a `git archive` extract needs `git init` there to find its root
- doctrine dispatch projects phase refs in numeric id order (dispatch.rs), unsafe for a nonmonotonic plan (RV-045 F-26)
- `doctrine slice verify-vt` keywords are case-sensitive and exact: a phase can end green with its VT gate red; run verify-vt at each phase close (RV-050 F-1)
- a plan VT whose witness moves in a later phase (PHASE-07/VT-6 → PHASE-08) keeps its old keywords; cite the old row at the new witness (RV-050 F-1)

### Open
- reconcile: RV-050 Reconciliation Brief (design.md, slice-008.md, selector registry; REV DEC-038, DEC-040, DEC-045, RSK-001; doctrine IMP-538 note)
- user decisions owed: ISS-011 (stop deadline across binding/pause), ISS-012 (binding end notices), IDE-004 (authority to act on a turn)
- user's uncommitted edit: `~/flakes/features/agents/postal.nix` `POSTAL_REFEREE_DOCTRINE_RV` (PHASE-15)
- `handover.md` is the pre-execution handover, now stale: remove or supersede at close
- re-sequenced (human, 2026-12-23): 1–7, 16, 9, 10, 11, 13, then STOP at PHASE-18 (host trial without a referee and a review of
  the remaining work; outcome to be written here), then 8, 17, 12, 14, 15
- execute serially in plan order (`/execute`), not `/dispatch` (RV-045 F-26); a doctrine backlog item for dispatch order is not yet filed
- design editorial drift for reconcile (RV-046 F-11; plan.md readings)
- gate after PHASE-14: 28–30 s of 30 (test-broker 21–23 s critical path); one unexplained test-broker failure in 9 runs
- gate after PHASE-01: 28/28/27 s of 30 (`test-broker` 22–23 s critical path; `:rally` ~4 s, off it); after PHASE-13: 28 s in `nix develop` (test-e2e 13–14 s)
- the direnv/dev-envs shell must be reloaded to carry jujutsu from this flake (until then `jj` on PATH came from another project's dev tools); PHASE-13 gated via `nix develop -c just gate`
- PHASE-18 needs the user's consent (EN-1) for the host install (broker unit, launcher, `~/.local/lib/postal`, schema 6) and a
  backup + rollback (EN-2); PHASE-15 again for registering `doctrine-rv`

## Implementation run (2026-12-23, super-orchestrator seat)

- Order: plan.toml array order 1–7, 16, 9, 10, 11, 13; **halt before PHASE-18** (EN-1 needs the user's consent: host install).
- User ruling (2026-12-23): workers are Anthropic subagents (`capsule-worker` / `general-purpose`, Sonnet by default, Opus for judgement), **not** quotient pi.
- User ruling (2026-12-23): measure gate time every phase (record in phase notes); try to stay within the 30 s budget, but an overrun does **not** halt the run — log it in the Autonomy log and continue. This overrides the handover's "repeatable overrun → /consult". Never drop tests to fit.
- Host gate: `just gate` (prints elapsed seconds vs 30 s budget). Lint as you go: `just lint-lisp`, biome/eslint.
- Pre-existing untracked paths, leave alone: `.doctrine/review/04{4,5,6}-sl-008-plan-review-*`.
- Commit only the paths a phase changed (`git commit <paths>`); never `git add .`, stash, checkout.
- Background tasks enabled: child spawns run in background; parents are woken by notifications.

- User ruling (2026-12-23, mid-run): **PHASE-18 deferred, not dropped.** The trial needs host acts and the user's presence; it waits, with PHASE-15, for when the user is present. **Waiver:** PHASE-08/EN-2 and PHASE-12/EN-1 read "the PHASE-18 review outcome" — in its place the outcome is **proceed as planned** (user, 2026-12-23), to be revisited once the trial runs. Drive PHASE-08, 17, 12, 14 unattended; halt before PHASE-15 (host consent).
- Same ruling covers PHASE-14/EN-1's "PHASE-18 done": waived, since the user named PHASE-14 among the phases to drive unattended. PHASE-14 proves the sequence through real processes in the gate; the host trial stays with PHASE-18.
- Gate command from PHASE-13 on: `nix develop -c just gate` (jujutsu from this flake's devShell).

## Trial without a referee (PHASE-18, 2026-12-23)

Host install with the user's consent ("HEAD, go"): 11f2483 pushed and installed (broker, launcher, `~/.local/lib/postal` in
`~` and jail `agent`, pi pins), no referee registered; DB backup `20261223T022635Z-2691644`, then migration 6. `Stop` and
`Interrupt` merged into the Claude and Codex homes; Codex hooks approved. Record in detail: the phase sheet, "Findings".

- **Preflight rally ffa52b83** (EX-1): each harness's holder had three `Stop`s refused with the broker's words, the fourth
  allowed; a nudge then woke it. Esc in Codex paused the rally (`rally-paused` in live `postal tail`), the next prompt resumed it.
- **Trial rally 850a1337** (EX-2): Codex opened it with Claude, limit 4, on the "To rallies" text of `docs/install.md`; it ran to
  its limit in 2 minutes, 8 passes, with no human input, nudge, pause or stall. Refused `Stop`s: Claude twice, Codex once; each
  agent then sent and the turn passed.
- **EX-3:** in both harnesses a refused `Stop`'s continuation keeps its turn ID (Claude `0f8dc301`, `e68d4674`; Codex
  `01a2a0e7-c77d…`): the send cap is not reset by refusals.
- **Awkward:**
  1. The refusal text says "after 3 refusals in a turn"; the budget is per hold (DEC-058). After a nudge's wake the agent
     expected a fresh budget and was allowed at once.
  2. A nudge's wake reads "you have mail waiting… from other agents", and Claude Code frames it as "Another Claude session sent a
     message"; it is postal's own notice (IMP-008).
  3. (Inference) A wake is easy to miss in the Codex TUI: the user read Codex as not woken when it had been.
  4. The message that reaches the limit is delivered quiet after `rally-ended`; the partner sees it only at its next inbox look.
- **Output:** six agreed rewrites of the "To rallies" subsection (phase sheet), not applied.
- **EX-4 review (user, 2026-12-23): proceed as planned.** This ratifies the "proceed as planned" waivers of PHASE-08/EN-2,
  PHASE-12/EN-1 and PHASE-14/EN-1 recorded under the PHASE-18 deferral; the trial put none of the decisions behind 08, 17, 12, 14
  or 15 in doubt. Awkward points to the backlog: 1 → ISS-009, 2 → IMP-008 (existing), 4 → ISS-010; the rewrites → IMP-009;
  3 is an inference, not filed. Next: PHASE-15.

## Real run with a referee (PHASE-15, 2026-12-23)

Consent ("Yes, go"): `~/flakes/features/agents/postal.nix` gives the broker `POSTAL_REFEREE_DOCTRINE_RV` (uncommitted, for the
user); backup `20261223T032333Z-2801472`; broker log "referees: doctrine-rv" (EX-1). `just check-doctrine-contract` agreed on
RV-046 first. Details: the phase sheet, "Findings".

- **Run 1, RV-047** (code review of `referee/doctrine-rv.ts`, Codex raiser opened): 0 findings, concluded alone; `over`, 0 passes.
- **Run 2, RV-048** (`broker/core/rally.lisp`, same roles): 0 findings, concluded alone; `over`, 0 passes.
- **Run 3, RV-049** (same target, Claude raiser opened, Codex responder): 3 findings; `over` with 2 passes at 15:20:14. The
  broker and the referee did their part throughout (turn passes on the ledger's `awaiting`, stop refusals 3 per hold, nudges).
  Each party, woken onto its turn, declined to act without the user's authorisation — Codex on a peer's brief, Claude even
  with the grant in its opening prompt. The user authorised each once.
- **EX-2:** the referee's mechanics ran end to end unattended; the run as a whole needed two human inputs, for authority, not
  for postal. Filed as IDE-004 (where a narrow grant to act on a turn comes from, without trusting peer text).
- **EX-3:** DEC-056's early handover passed 1 of 2 turns early (the ledger flipped 11 s before the raiser's brief was sent).
- **Review output:** ISS-011 (stop deadlines across rally state changes), ISS-012 (end notices for binding rallies), from
  RV-049 F-1 and F-2; F-3 aligned.
- **VH-1 (user, 2026-12-23):** complete, with the C-539 variance (two authorisations; IDE-004).

## Autonomy log


- PHASE-01 · worker = Sonnet capsule-worker (user ruling: Anthropic subagents) · close instruction-following (SQL, contract tests) · decided
- PHASE-01 · local design readings for unspecified fact columns (`:rally-bound`/`:turn-passed`/`:rally-ended`/`:rally-paused` column effects, `stop-allowed-since-notice-p`, `:rally-opened :parties`), scope, contracts and decisions unchanged · decided (for the ledger at reconcile):
  - `:rally-opened` takes `:holder` and `:parties` (`:launch :opener :label`); with a holder, hold_started_at = notice_at = now
  - `:rally-bound`: state open, holder, hold_started_at = notice_at = now, notice cleared (a first hold's N is the bind time)
  - `:turn-passed`: hold_started_at = now; notice, notice_at, stop_allowed_at, refusals, nudges cleared
  - `:rally-ended`: holder and hold columns cleared, notice NIL, both party rows live = false; `:rally-paused` sets state only
  - `stop-allowed-since-notice-p` = stop_allowed_at set and (notice_at null or stop_allowed_at >= notice_at); `notice-age` from rallies.notice_at
- PHASE-01 · migration 0006 comments drop `;` (pomo splits on it); SQL identical to §3 · editorial · decided
- PHASE-01 · gate 28/28/27 s warm (baseline 27); within 30 s budget · no action · decided
- PHASE-01 · `read-history` shows turn/rally notices as `stranded-notice` in tail history; owned by PHASE-09/EX-2 (tail history of both notice kinds) · deferred to that phase, no backlog item (in scope of this slice)
- PHASE-02 · workers = 2× Sonnet capsule-worker (Lisp+examples; TS builders/readers) · close instruction-following · decided
- PHASE-02 · local readings, scope unchanged: `limit` > 20 is `field-too-long` (as `thread`'s limit), 0/negative/non-integer `bad-message`; `referee` length bound 64 like `ref`/labels; all-or-none and `mine`≠`theirs` checked in the `rally-open-from` maker; stop-check `pending` example carries `rally`/`words` (readers treat optional); report-interrupt example state `paused` · decided
- PHASE-02 · interim guard `*unlanded-request-types*` (broker/broker.lisp) + `*rally-matrix*` (broker/t/rally-test.lisp); PHASE-07/09 remove entries and flip rows · decided
- PHASE-02 · gate 28/27 s warm; within 30 s budget · no action · decided
- PHASE-02 · inbox notices render via `inbox-text.ts`'s unknown-entry fallback until PHASE-10/11 (§8) · deferred to those phases (in scope)
- PHASE-03 · worker = Sonnet capsule-worker · close transcription of EX-1..8 into pure core + contract tests · decided
- PHASE-03 · DRY moves outside rally.lisp, behaviour unchanged: `json-object` mail→json.lisp, `short-id` notification→fields.lisp, `rally-open-problem` in protocol.lisp shared by `rally-open-from` and `open-answer`; `refusal`/`acceptance` now live in rally.lisp, imported by mail.lisp · decided
- PHASE-03 · local readings, scope unchanged: `turn-pass-bodies (view to-launch reads)` with a `rally-reads` struct (old holder's open wakes, `notice-pending-p`, pre-minted notice IDs; C-543); notice-pending-p is a read, not a view slot (seen ≠ acknowledged); `transition` takes plain-list events and returns `:end reason`/`:bind`/`:pass`/`:unchanged`, rules 11–14 slot before the default row; no-referee message passes only from the holder; `parse-answer` returns `(values answer fault)`, binding-time role mismatch goes to rule 6 `roles-differ`, after binding it is the fault; limit 1–20 is the request type (no separate open refusal); `end-bodies :settle-p nil` is PHASE-05/EX-5's `:gone` stranding hook; `turn` words are generic ("Act on <ref> in its own system"), not doctrine-specific · decided
- PHASE-03 · gate 30/31/29 s (worker) and 28 s (orchestrator) warm; one 31 s overrun, test-broker 23–25 s critical path; per user ruling logged, not halting · decided
- PHASE-03 · for PHASE-05: decide's `stamped-by` puts `:launch` first via `list*`; facts already carrying `:launch` (old-holder `:delivery-acknowledged`, sender-less notices `:launch nil`) must not be re-stamped or the messages CHECK breaks · deferred to PHASE-05 (in scope)
- PHASE-03 · friction: all core test files share one package, so same-named helpers silently redefine each other (worker hit `json-value`, `body-value`, `*rally-id*`) · deferred to IMP-007
- PHASE-04 · worker = Sonnet capsule-worker · criteria transcription with readings pre-resolved in plan.md; no Opus needed (no failures) · decided
- PHASE-04 · local readings, scope unchanged: `rally-tick-bodies (view reads &key claims fresh)` takes claims/fresh as rally-ID lists; one ask per tick (restart, else fresh, else 60 s timer); steps 3 (stop deadline) and 4 (drop) exclusive in one tick, the drop found at the next tick (a same-transaction `:stop-allowed` would count as since N); stop-check target generation = asked+1 (holds with or without a run outstanding); new `hook-reads` (run-current-p, turn, attempt, attempt-rally) for per-request reads; `words` ride every stop-check answer while L is in a live rally; report-interrupt answers `{rally, state}` whenever L is in a live rally, `{}` otherwise (PHASE-02 `paused` example unchanged, still correct); null notice counts as seen in condition b; stall's human notice is a `rally-notice` `:message-sent` with `:launch nil` · decided
- PHASE-04 · gate 28 (worker), 29/28 s (orchestrator) warm; within budget · decided
- PHASE-04 · for PHASE-05: first stop-check of the holder emits no `:party-acted` (uses `ask-bodies`); decide adds it per the planning reading (C-156); `:stop-attempted`/`:stop-resolved` carry explicit `:launch`, do not re-stamp · deferred to PHASE-05 (in scope)
- PHASE-04 · `notice-text :stop-check` words address the holder even in answers to a non-holder (hook ignores them unless `hold`) · deferred to PHASE-11 (in scope)
- PHASE-05 · worker = Sonnet capsule-worker · criteria transcription into core wiring + contract tests; no failures, no Opus · decided
- PHASE-05 · `stamped-by` stamps only launch facts: a body with its own `:launch` or in `*rally-facts*` stays as is (store's fact-case rejects `:launch` on rally-only facts); `*rally-facts*` must stay in step with the store · decided
- PHASE-05 · local readings, scope unchanged: end notice on retirement/new run goes only to the other party; rule 12 applies only when report-turn starts a new turn, activity on every report-turn; holder's `:party-acted` follows `:stop-attempted` on the attempt's first request only; a passing message records no `:party-acted` (an act before N does not count); close text runs send rules (rally id, quiet, no wake, no free pass) and its answer has no `rally` member; reply to turn/rally notice says "a notice from postal cannot be replied to; use ack"; a sender-less `:message-sent` notifies with title "postal: rally notice" (notification.lisp) · decided
- PHASE-05 · rally-open/close/stop resolve via `answer-mail` (replay, request-conflict); `answer-mail` now carries effects · decided
- PHASE-05 · gate 29 (worker), 30 s (orchestrator); within budget · decided
- PHASE-05 · for PHASE-07: store builds the new reads (`send/reply-reads :rally :rally-reads`, `ack-reads :rally`, `turn-reads` rally, `check`/`hello-received` rally + rally-reads, `hook-received`, `open/close/stop-request-reads`, `referee-answered`, `rally-ticked`); `(:ask-referee rally generation)` follows `:answer`, before `:notify`, needs `commit-change` handling; rally-open replay reads the request record first · deferred to PHASE-07 (in scope)
- PHASE-06 · worker = Sonnet capsule-worker · tightly specified runner/registry contract; no failures, no Opus · decided
- PHASE-06 · local readings, scope unchanged: blank `POSTAL_REFEREE_<bad>` ignored (blank checked first); values trimmed like `POSTAL_NOTIFY`, registry sorted by name; `referees` takes the environment list (whole-env read), not getenv; runner `limit` required, `:start-failed` for any `run-program` error (missing program or directory); notifier logs "failed: the program could not start" for it; `+poll-interval+` moved to the runner and re-exported by the notifier (an unchanged notifier test asserts it); `make-broker :referees :referee-limit` (10 s) stored on read-only slots · decided
- PHASE-06 · orchestrator added docstrings carrying the literal VT-2 keywords "RV-042 F-21"/"RV-045 F-6" (test names had them hyphenated) · decided
- PHASE-06 · gate 28/30 s (worker), 28 s (orchestrator); within budget; test-rally alone ~3.5 → 5.7 s, off the critical path · decided
- PHASE-06 · for PHASE-08: `(run-program-with-deadline path (list path reference) :directory worktree :limit (broker-referee-limit broker) :capture t :stop-p …)` → (values outcome stdout-octets stderr-head); look up with `(cdr (assoc name (broker-referees broker) :test #'string=))` · deferred to PHASE-08 (in scope)
- PHASE-07 · workers = 2× Sonnet capsule-worker (part A launch socket + mail + reads; part B human `rally-stop`, retirement, EX-5 scenarios), plus one follow-up to part B · close criteria transcription; no failures, no Opus · decided
- PHASE-07 · split into two sequential workers within the phase (no new phase ids); part A committed separately (56a510b) as a green checkpoint · decided
- PHASE-07 · local readings, scope unchanged: rally reads always mint two (message . delivery) pairs and read the holder's open wakes when a live rally exists (a pass uses the first); hello/check read the rally only on a new run or `:gone` (`new-run-p` exported from decide); hooks always read it; `*rally-facts*` already matched the store (guard test added); no example under `protocol/examples/` differed from the real answers · decided
- PHASE-07 · `rally-stop` prefix follows DEC-039: `read-rally-prefixes` returns candidates (capped at `+prefix-read-limit+`), `resolve-stop-request` reuses `resolve-candidate`, several → `ambiguous-id` with candidates (worker first read ambiguity as `no-such-rally`; orchestrator corrected against DEC-039); `candidate` direction/party now optional for rallies · decided
- PHASE-07 · `change-as-human` takes the decide function (`decide-rally` for `rally-stop`) · decided
- PHASE-07 · gate 30 (part A), 32 then 29 (part B worker), 29/29 s (orchestrator) warm; test-broker 22–25 s, test-rally 10–11 s in gate (~6.7 s alone); one 32 s overrun, per user ruling logged, not halting · decided
- PHASE-07 · for PHASE-16: tick and referee-answer need their own per-rally commit path (`change-as-human` is the human's); `:ask-referee` reaches `carry-out` (observed via `call-noting-referee-asks` in rally-test) · deferred to PHASE-16 (in scope)
- PHASE-07 · for PHASE-09: `rally-show` reuses `read-rally-prefixes` + `resolve-candidate` with a `resolve-request` clause; switch its matrix row and drop it from `*unlanded-request-types*` · deferred to PHASE-09 (in scope)
- PHASE-07 · test helpers: `with-mail` registers launches under the test PID, `with-ending-launches` under sleep PIDs, so retirement and new-run cases cannot share a setup; FiveAM `(is x)` on a bare variable silently drops the check · friction, noted
- PHASE-16 · worker = Sonnet capsule-worker (+1 follow-up) · criteria transcription into tick wiring + DB contract tests; no failures, no Opus · decided
- PHASE-16 · `change-as-human` renamed `change-memoryless` (human and rally ticks share it; NIL input = nothing to change), not a parallel path · decided
- PHASE-16 · `check-rallies` reads live rally IDs (state <> ended) in its own read transaction, then one change per rally; `check-launches` now runs 3 transactions in `a-stop-answers-what-is-committed-and-starts-nothing` (2 → 3, contract updated, not weakened) · decided
- PHASE-16 · local readings, scope unchanged: a superseded attempting wake stays `attempting` (seen) until its hint result, then ends `unneeded`; superseded/paused notices are marked seen as well as `unneeded` (existing `wakes:see`) · decided
- PHASE-16 · orchestrator mutation check found EX-1's "check-launches runs the tick" untested (tests called `check-rallies` directly); worker added a witness (b case ticks via `check-launches`), shown red then green · decided
- PHASE-16 · worker wrote code before tests (no separate red step for the first pass); compensated by the mutation check · friction, noted
- PHASE-16 · gate 30 (worker), 29 (worker follow-up), 29 s (orchestrator; test-broker 23 s); test-rally ~7.0 s alone, 575 checks; within budget · decided
- PHASE-16 · for PHASE-08: claims in `rally-tick-input` (now `'()`); marker test's tick case → one invocation and a bind; its later ask lists `((r 1) (r 1) (r 2))` change accordingly · deferred to PHASE-08 (in scope)
- PHASE-16 · for PHASE-17: the fresh set in `rally-tick-input`; a fresh binding rally is never asked by the tick until then · deferred to PHASE-17 (in scope)
- PHASE-09 · workers = 2× Sonnet capsule-worker (part A EX-1/EX-2 rally-show + notice views; part B EX-3/EX-4 events + tail) · close criteria transcription; no Opus · decided
- PHASE-09 · baseline gate before the phase 35 s (machine load; test-broker 29 s), part A gate 29 s (worker and orchestrator) · decided
- PHASE-09 · part A local readings, scope unchanged: turn/rally notices are tail message events named by their kind (`turn-notice`/`rally-notice`, no sender), like `stranded-notice`; `more` only on the human's answer (launch answers match their examples exactly, examples unchanged); `round` = min(limit, floor(passes/2)+1); `since_turn` floored seconds; a launch naming a rally it is not party to gets `no-such-rally`; interim `*unlanded-request-types*` guard removed with no orphan tests · decided
- PHASE-09 · part A fixed a latent defect: `read-delivery-prefixes` put `:NULL` into a notice candidate's party, so a human `ack` of a turn/rally notice answered `internal` · decided (in scope, EX-2)
- PHASE-09 · orchestrator mutation check (launch party filter in `rally-show-answer` removed) → 3 rally-suite failures; wiring covered · decided
- PHASE-09 · part B local readings, scope unchanged: every rally event carries `rally`, `project`, `referee`, `reference`, `parties` ([{launch, name}], opener first); `turn-passed` adds `from`/`to`/`round`/`limit` (`:turn-passed` fact gains `:from`, the old holder; store ignores it); `referee-faulted` adds `code`, `rally-ended` `reason`; `:rally-ended :refused` → `rally-refused` (no reason); `:rally-state-changed` → stalled/open gives `rally-stalled`/`rally-resumed`; `:rally-bound`, `:rally-noticed` give none; rally context read in a separate query only when a fact names a rally · decided
- PHASE-09 · EX-4 filter semantics: evidence — `tail` filters are client-side (`cli/format.ts` `eventMatches`/`EVENT_PARTIES`); the broker's `tail` request has only `history`/`full`. Broker side carries the filter fields (project, parties, directional from/to); the matching moves to PHASE-10/EX-3 (`EVENT_PARTIES` entries for the nine rally events, `turn-notice`, `rally-notice`; directional `turn-passed`, symmetric others, reused name), tested in PHASE-10/VT-4. PHASE-10/EX-3's "unchanged in the CLI" read as "no new CLI flags" · decided (plan adaptation, scope unchanged)
- PHASE-09 · part B gate 29 s (worker), 29 s (orchestrator; test-broker 23, test-rally 11); mutation check (rally event context dropped from `read-event-context`) → 2 rally-suite failures · decided
- PHASE-09 · commits e569642 (A), 6bc163a (B) · decided
- PHASE-10 · workers = 2× Sonnet capsule-worker (part A EX-1/EX-2 tools + inbox text, +1 follow-up; part B EX-3 CLI + tail filters) · verbatim §8 transcription; no Opus · decided
- PHASE-10 · part A local readings, scope unchanged: pure `client/rally-text.ts` (`rallyBlock`, show/open/close texts) shared with the CLI; `rallyShowHasMore` beside the unchanged `readRallyShow`; agent show text uses the full rally ID (so it can be passed to close) and party names; `limit` schema type `number` (range in the description; existing test forbids min/max keywords); notice header "Notice from postal (<kind>) …; Acknowledge it with postal_ack; do not reply." between the usual begin/end lines · decided
- PHASE-10 · part A worker first dropped a partial referee group before sending (silently opening without a referee); orchestrator had it forward the fields as given so the broker's all-or-none `bad-message` reaches the agent (red observed, then green) · decided
- PHASE-10 · part A gate 29 s (worker), 30 s (orchestrator); commit e497dd0 · decided
- PHASE-10 · part B local readings, scope unchanged: `rally show` reuses `readRallyShow` + `rallyBlock` with an 8-char short ID; `more` uses the CLI's existing `MORE_TEXT` path (orchestrator removed part A's then-unused `rallyShowHasMore`); empty `rally show` prints nothing like `list`/`thread`; `rally stop` prints `rally <id8> ended <reason>`; rally IDs typed 6–36 chars; tail line formats chosen (§8 gives none), missing referee shown `-` in tail; notice rows in thread/queues are from `postal` with `to_project`; human `inbox` CLI unchanged (not in EX-3) · decided
- PHASE-10 · part B fixed a project-column bug for a notice row in its recipient's queue (read the null `from_project`) · decided (in scope)
- PHASE-10 · orchestrator mutation check (`either.some` → `every` in `matchesParties`) → the RV-042 F-27 tail filter test fails; wiring covered · decided
- PHASE-10 · part B gate 29 s (worker), 30 s (orchestrator; test-broker 22, test-client 11); commits e497dd0 (A), 57cbe78 (B) · decided
- PHASE-10 · for PHASE-11/13: agent inbox text's first line still calls the enclosed text untrusted, loose for postal-authored notices; human `postal inbox` rendering of notices not touched · deferred to PHASE-11 (in scope there if §8 covers it)
- PHASE-11 · workers = 2× Sonnet capsule-worker (part A EX-1..EX-4 shared stop attempt, hook, settings, blanking; part B EX-5 pi) · criteria transcription with byte-exact hook output; no failures, no Opus · decided
- PHASE-11 · DRY: the stop attempt is one function, `client/stop-attempt.ts` `stopAttempt(request, {interval, deadline})`, used by the hook (250 ms / 3 s in its own 4 s limit) and pi (same timing, injectable) · decided
- PHASE-11 · PHASE-04 hand-forward (words addressed to the holder ride answers to a non-holder) resolved client-side: words are used only on `hold: true`; broker unchanged; tests in stop-attempt and hook (orchestrator mutation `hold ?` dropped → both fail) · decided
- PHASE-11 · local readings, scope unchanged: `MainEvent` gains optional `kind` (`Stop`/`Interrupt`), absent for the prompt events; Stop has no turn, Interrupt's turn read as a prompt's (`prompt_id ?? turn_id`); Interrupt without a valid turn does not connect; a hold answer without words allows; the block prints only inside the 4 s limit; two legacy "ignored event" tests used `Stop` as the ignored name and now use `PreToolUse` (same behaviour tested); pi's settle event has no `aborted`, so the aborted guard reads `ctx.signal?.aborted` (pi already skips before_settle for an aborted run); pi's type definitions are not installed, shapes taken from extensions.md · decided
- PHASE-11 · mutation checks: Stop limit back to 1 s → VT-5 test fails; pi report turn from `unseen` → both agent_settled tests fail · decided
- PHASE-11 · part B worker wrote code before tests; red shown by removing the handlers · friction, noted
- PHASE-11 · PHASE-10 hand-forwards outside PHASE-11/13 criteria: human `postal inbox` renders turn/rally notices as letters (ISS-008); agent inbox first line calls postal notices untrusted agent text (IMP-008) · deferred
- PHASE-11 · gate 29/29 s (workers), 30 s (orchestrator; test-broker 23, test-client 11, test-e2e 12); within budget; commit f322583 · decided
- PHASE-13 · workers = 2× Sonnet capsule-worker (part A EX-1..EX-3 launcher jj roots, TestHost, flake, VA-2; part B EX-5 no-referee end to end) · criteria transcription with a failure matrix and negative controls; no Opus · decided
- PHASE-13 · local readings, scope unchanged: jj has no GIT_DIR-like variable, so it runs with git's env (GIT_* removed, LC_ALL=C); "outside" = stderr prefix `Error: There is no jj repo`; output with a control character or not one absolute path refuses; an empty `.jj/repo` file refuses; jujutsu is appended LAST to postal-launch's PATH (host's tools win; it leaks into the harness env, benign); tests init with `jj git init --no-colocate` (this jj defaults to colocated) · decided
- PHASE-13 · fixed in scope: the launcher package lacked `client/rally-text.ts` (imported by cli/commands.ts since PHASE-10), so `nix build .#postal-launcher` failed its installCheck · decided
- PHASE-13 · VA-2: built `.#postal-launcher` locally (no install); the built `postal-launch claude`, run under `env -i` with a PATH lacking jj (fake zmx), registered from a secondary non-colocated workspace's subdirectory with project = main's basename, worktree = secondary root · decided
- PHASE-13 · end to end: `runHook`/`hookEvent` helpers (real `node hook/postal-hook.ts` child) and `TestHost.turnNoticeWakes`, reusable by PHASE-14; rally opened with `adapter.request("rally-open", …)`; `just test-rally-e2e` runs it alone (~2 s); F-20 asserted as "the final send adds no turn notice and no wake", counted just before it, because the opener's allowed fourth Stop sets the drop marker and a tick may nudge first (real behaviour, DEC-059 a) · decided
- PHASE-13 · orchestrator mutation check: jj fallback widened to any non-zero exit → "a jj that fails" row fails · decided
- PHASE-13 · gate runs in the project's devShell (`nix develop -c just gate`, jujutsu from this flake): 28/28 s (orchestrator), 28/29/29 s (workers); test-e2e 13–14 s, test-broker 22 s; within budget · decided
- PHASE-13 · flaky: test-rally `A-REGISTERED-REFEREE-OPENS-A-BINDING-RALLY-…-RV-045-F-32` failed once in ~9 gate runs, passed on rerun (friction recorded) · friction, noted
- PHASE-13 · commit a341915 · decided
- seat · PHASE-18 deferred by user ruling; PHASE-08/EN-2 and PHASE-12/EN-1 waived to "proceed as planned"; order now 08, 17, 12, 14, halt before 15 · escalated → user decided
- PHASE-08 · EN-2 read as waived (user ruling 2026-12-23: "proceed as planned") · decided
- PHASE-08 · workers = Opus capsule-worker (part A: claims under the lock, referee.lisp, run threads and join, flake diagnosis) + Sonnet capsule-worker (part B: VT-6/VT-4 contract tests) · concurrency judgement / criteria transcription; no failures · decided
- PHASE-08 · local readings, scope unchanged: argv = [path, reference] (SBCL `run-program` sets argv0 itself, so the runner gets `(list reference)`; the plan's hand-forward `(list path reference)` would have made the path argv1); claim dropped under the lock just after the `referee-answered` commit, matched to its generation (equivalent: answered = asked in that window, and an ask-again has already re-claimed g+1); an `:ask-referee` whose generation is already claimed is not carried out; the tick counts a claim only when it equals `asked`; worktree/referee/reference read under the lock in `carry-out` (`read-referee-run`), effect shape unchanged; duplicate/late answers dropped by the core's existing `answer-outstanding-p`; minimal start-failed answer when the name is unregistered or the thread cannot start (tests are PHASE-17/EX-2) · decided
- PHASE-08 · `stop-broker` stops the broker before releasing test latches (fixture `with-referee-broker`), and joins runs within one shared `+join-limit+` · decided
- PHASE-08 · flake RV-045-F-32 diagnosed: the test read its `carry-out` notes as soon as the client had its answer, racing the connection thread's `:ask-referee` (carried out after `:answer`); a 0.3 s injected delay reproduced it deterministically; fixed by waiting on observable conditions (held call, run readiness marker, view), no assertion weakened; test-rally 12/12 (part A) + 5/5 (part B) + 3 gates green · decided
- PHASE-08 · `call-with-wrapper` (t/test-threads.lisp) now nests: `sb-int:encapsulate` silently replaced a same-type wrapper · friction, fixed
- PHASE-08 · mutation checks: no claim taken → 12 rally-suite failures (orchestrator); join-runs off / stop-p nil → VT-7 fails; drop-claim ignoring generation → VT-1 fails; settle, refusal codes, argv, stop target, re-ask, re-resolve mutations each red (part B) · decided
- PHASE-08 · gate 29 s baseline; 28/28 (part A), 28/28 (part B), 29/28/29 s (orchestrator); test-rally ~11 s, 803 checks; within budget · decided
- PHASE-08 · for PHASE-17: start-failed matrix, fresh set, restart/shutdown, 0.5 s timeout case; fixture `broker/t/stub-referee.lisp` (`with-referee-broker`, latches, `(setf stub-referee-answer)`) is reusable; runs of one stub must not overlap · deferred to PHASE-17 (in scope)
- PHASE-08 · commit 606499a · decided
- PHASE-17 · workers = Opus capsule-worker (part A: thread starter, fresh set, restart/stop; user ruling reserves Opus for restart/shutdown concurrency) + Sonnet capsule-worker (part B: fault matrix and timer, criteria transcription); no failures · decided
- PHASE-17 · local readings, scope unchanged: `fresh` = the live rallies read in `make-broker` (a rally opened after the start already has a claimed run and is not asked twice); a rally leaves it only after its tick's change commits (a failed tick keeps it fresh); rallies that end unticked stay in the set, harmless; thread starter key named `:start-thread`, signature (function name); a run that cannot start now logs why (was a silent `ignore-errors`); a signal reads as `exit-nonzero` (no separate code, per `parse-answer`); paused/stalled timer cases set state by SQL on a bound rally · decided
- PHASE-17 · reds: part A by absence for start-failed after restart, signalling starter, fresh; failed-answer change and stop-during-latched-run pre-existed (PHASE-08/16), shown by mutation; part B all by mutation (behaviour pre-existed): exit code, not-a-party, fault limit, timer clause, rule 8, `:timeout`, stdout limit · decided
- PHASE-17 · orchestrator mutation check: fresh set empty at start → 8 rally-suite failures (fresh, both start-failed tests) · decided
- PHASE-17 · gate 27 s baseline; 28/29 (part A), 28/29 (part B), 29/29/28 s (orchestrator); test-rally ~15 s (898 checks), test-broker 22 s critical path; within budget, headroom ~1 s · decided
- PHASE-17 · for PHASE-12/14: `stub-referee` takes `(setf stub-referee-behaviour)` (shell text in place of printing the answer); `rally-fault` returns NIL for a null column; `call-with-next-broker` takes `:limits` (use `stub-limits`) for restart scenarios; gate headroom ~1 s — budget new tests · deferred (in scope)
- PHASE-17 · commits ece832e (A), d15c8cd (B) · decided
- PHASE-12 · EN-1 read as waived (user ruling 2026-12-23: "proceed as planned") · decided
- PHASE-12 · worker = Sonnet capsule-worker (fixtures and contract tests transcribed from EX-1..EX-5; multi-file mechanical: justfile, tsconfig, biome, flake); no failures, no Opus · decided
- PHASE-12 · local readings, scope unchanged: historical ledgers recorded via `git archive <rev> .doctrine` + `git init` in scratch (no checkout, user rule); no open ledger in history awaited the responder, so `awaiting-responder-open.json` is real `doctrine show --json` output from a scratch copy of RV-043 with one finding raised; bfd6087 second raiser case skipped (optional); `main(argv.slice(2))` so the reference is process argv[2]; `Answer` is an interface (eslint) · decided
- PHASE-12 · the git flake sees tracked files only, so `nix build .#postal-referee-doctrine-rv` and `just check-doctrine-contract` work only once `referee/` is committed (same trap as PHASE-13) · friction, noted
- PHASE-12 · orchestrator mutation check: the `raiser` case answering the responder → 1 of 14 referee tests fails · decided
- PHASE-12 · VH-1 `just check-doctrine-contract` against the installed doctrine: RV-046 (none → over) and RV-43 (raiser) agree · decided
- PHASE-12 · gate 28/28/29 s; test-rally now 18–19 s (was ~15), test-broker 22 s critical path; nix build ok; commit 8a933ff · decided
- PHASE-14 · EN-1 "PHASE-18 done" read as waived (user ruling 2026-12-23: "proceed as planned"; host trial stays with PHASE-18) · decided
- PHASE-14 · workers = 2× Sonnet capsule-worker (part A EX-1/EX-2 end to end, criteria transcription; part B EX-3 documents checked against code); no failures, no Opus · decided
- PHASE-14 · local readings, scope unchanged: `TestHost.stubReferee()` (answer file swapped by rename; calls recorded after answering) and `startBroker({referees})`; shared `startRallyPair`/`showRally` extracted, no-referee test's assertions unchanged; one Stop refusal asserted (each Stop asks the referee again; the three-refusals path is the no-referee test's); the new holders do not report turn start (it would add asks racing the stub) · decided
- PHASE-14 · part A red was shown by breaking the registry mapping (helper written before the test) → `no-such-referee` · friction, noted
- PHASE-14 · orchestrator mutation check: rule 8 (`over` → end) made `:unchanged` → the stub-referee end to end fails, the no-referee one passes · decided
- PHASE-14 · docs: hook limit in development.md was stale (1 s; Stop is 4 s) and fixed; design §5/§8 claims checked against code (10 s referee limit, `fault` in rally show) · decided
- PHASE-14 · gate budget: 30/30/28/28 s (orchestrator), 29/29/29/28 s (worker); test-broker 21–23 s critical path, test-program 20, test-rally 18, test-e2e 13–14 (new test ~1.8 s, off the critical path); within 30 s, headroom 0–2 s; no restructuring needed · decided
- PHASE-14 · test-broker failed once in 9 gate runs (worker run, output not kept), not reproduced in 4 orchestrator runs; Lisp-only, untouched by this phase · friction, noted
- PHASE-14 · commits 319dad5 (A), 508b591 (B) · decided
