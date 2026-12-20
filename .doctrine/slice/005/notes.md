# Notes SL-005: Mailbox and agent tools

Durable per-slice scratchpad — tracked in git. The place to lift anything from a
disposable phase sheet (`.doctrine/state/.../phase-NN.md`) that must survive
`rm -rf` before the slice close-out audit harvests it.

## Harvest
<!-- single-copy: updated in place each harvest; ids only, never restated content -->
fresh-as-of: 2026-12-20 · design locked (run revision 42) · f170c8e (nothing committed since)

### Produced
- SL-005 design locked: design.md, run dr-01a28cc2 at revision 42; RV-031 disposed waived (informal passes); slice scope and selectors updated
- DEC-016..DEC-024 from the run; DEC-025 minted (conversation reports wired); corrections appended to DEC-022 and DEC-023
- uncommitted: design.md, slice-005.md/.toml, notes.md, DEC-022/023/025 records; gate (`doctrine check gate`) not run, no code changed

### Learned
- none routed to memory. Process fact for the notes: a quotient `judgement` pi run cannot write into the checkout (read-only), so its report must come back as the final reply.

### Open
- CLI follow-up slice, not yet created
- `docs/brief-v0.1.md` §9 build order stale
- plan's first probes: pi `registerTool`, Codex hooks and env, Codex `_meta.threadId` (EVD-027), 960 KiB inbox budget
- RSK-002, CHR-009 carried from the slice

## Review passes (RV-031)

Three informal passes on the design draft:

1. pi first pass: 10 findings.
2. GPT (gpt-6.2-sol): 9 findings.
3. pi, verify only: 5 slips, fixed.

What changed: revisions R-1 to R-24a in design.md (design run revisions 32 to 36). Among them: the `send` rule order and its codes;
`not-yours` for unknown IDs; `mail.lisp` as a leaf; `self-identify` recorded and refused with `old-run`; an `inbox` budget of 960 KiB
with `more`; no mail text in the log; the rollback note. Q1 (only `self-identify` carries a conversation, DEC-022 corrected) and Q2
(wire conversation reports now, DEC-025) were answered by the user. The scope gained DEC-025, and selectors for `hook/` and
`docs/development.md`.

Not verified. The plan must probe these first:

- pi's `registerTool` API: no code in this repository uses it.
- Codex support for `SessionStart` and `UserPromptSubmit` hooks, and whether a hook's environment still holds `POSTAL_SOCKET`.
- Codex `_meta.threadId` on a tool call (spike, EVD-027).
- The `inbox` budget of 960 KiB under real escaping.

No further review pass is needed. Slips in the recipe go to red/green tests.

## Open follow-ups

- The CLI follow-up slice does not exist yet.
- `docs/brief-v0.1.md` §9: the build order is stale (CLI after wakes).

## Implementation run

Started 2026-12-20 with `/super-orchestrator`, in the main worktree, on `main`. Each charter points here.

- **Host gate:** `just gate`, from the repository root. Baseline at 4c6219c: green in 18 s of the 30 s budget. It already runs its parts
  side by side.
- **quotient forms:** `read` cannot write to the checkout. `implement` can, and passes every gate recipe except `lint-sh`
  (`shellcheck` is missing there). `pi`, `codex` and `claude` are missing in both, so a probe of a real harness runs on the host.
- **Workers (user, 2026-12-20):** choose Sonnet or pi by which gives the best result for the specific task, and tune as the run goes.
  This replaces "pi by default". Record what each was used for and how it did.
- **DEC-020:** its correction is committed (4c6219c). No wake field.
- **PHASE-01 and PHASE-02/03 run side by side.** The plan says the broker phases do not wait for the probes. PHASE-01 edits no source.
- **PHASE-11 needs the user** (its EN-2: the push, the broker upgrade, the edits of the harness homes). The run stops before it.

- **`name-reused` across projects (user, 2026-12-20):** accepted as designed. A sender may learn that a live launch somewhere on the host
  holds the name it gave. The answer names no project and no launch.
- **A send whose answer was lost (user, 2026-12-20):** SL-005 stays as designed; IMP-004 has the problem.

- **PHASE-11 (user, 2026-12-20):** agreed to the push of `main`; to the edits of the host, `agent` and `agent-research` homes (files, entries, pi
  pins) after the broker upgrade; and to stopping and starting the live broker for two checks. The user runs the upgrade, because
  `just home-switch` also builds their uncommitted changes in `~/flakes`.
- **Codex's hooks (user, 2026-12-20):** they stay in `config.toml`, with the warning about two files.

## Autonomy log

One line per decision: phase, what, why, tier (decided / deferred / escalated).
- PHASE-02: in facts, `:content` and `:result` are JSON text, `:refs` is a list, and in `:claim-set` a missing key keeps while NIL clears;
  the design leaves the Lisp form open. (decided)
- PHASE-02: a process test expected exactly migration 1 after a start; it now expects that some are recorded. (decided)
- PHASE-01: the jailed probes ran a copy of the real jail script with the SL-002 mounts and an empty jail home, not a temporary edit of
  `flake.nix`. That edit would have changed the jails and pi forms that PHASE-02 uses. (decided)
- PHASE-01: `spikes/hook.ts` gained `POSTAL_PROBE_LOG`, which records the event and the two postal variables. (decided)

- PHASE-10 (seat): the MCP server's path. Claude: `command = "node"` with `${HOME}/.local/lib/postal/mcp/postal-mcp.ts` in `args`. Codex:
  `command = "sh"`, `args = ["-c", "exec node ~/.local/lib/postal/mcp/postal-mcp.ts --harness codex"]`. Why: `~` is not expanded in
  `args` (EVD-038); both forms were seen to work, and neither names a user. This corrects the command in design §4 and PHASE-10/EX-1 and
  EX-2; the file, the flags, `required` and `env_vars` stay. PHASE-10 checks both jailed. For `/audit`: design text differs. (decided)
- PHASE-10 (seat): the install guide gains Codex's hook approval, per home and again if the command changes, with a check that a
  report arrives (EVD-039). (decided)

- PHASE-05 (seat): not split in the plan. Two charters do it in turn: first EX-1 and EX-2 (reads, wiring, behaviour over the socket),
  then EX-3, EX-4 and EX-6 (limits, log, atomic writes), which completes the phase. EX-5 holds for both. Why: a PHASE-12 would move
  criteria whose ids are fixed, and change the ledger, for the same result. (decided)

- RV-032 fix-now: postal's Codex hooks in `harness/codex/hooks.json` have no `timeout`, as the `config.toml` tables had none; the old
  tables are removed by the guide's awk (tested on a copy of the old fragment); their two trust entries may stay. (decided)
- RV-032 fix-now: F-10's text is the field error plus the form, "bad value in field: to: a launch ID from list-agents, like
  postal.12@...", through an optional fifth element of a field rule. F-11's `not-yours` text is shared by reply, ack and status, so it
  stays. F-17's text is the ruling's, "postal: POSTAL_RUN is missing; no messaging"; the adapter state stays `no-socket`. (decided)

## Probes (PHASE-01)

2026-12-20: pi 1.10.0, codex-cli 0.177.3, Claude Code 2.1.353. All run by the sub-orchestrator; no worker was used.

| criterion | result | record |
|---|---|---|
| EX-1 pi tools and session events | positive | EVD-034 |
| EX-2 hooks and their environment, jailed and unjailed | positive | EVD-035 |
| EX-3 Codex `_meta.threadId` equals the hook's `session_id` | positive | EVD-036 |
| EX-5 Claude's user-scope MCP file: `~/.claude.json`, key `mcpServers` | positive | EVD-037 |

Two findings beside the criteria, both for PHASE-10 and PHASE-11; neither blocks PHASE-07, 08 or 09:

- **Negative, needs `/consult` before PHASE-10:** `~` in an MCP server's `args` is not expanded (EVD-038). Design §4's `node ~/.local/lib/...` fails in
  both harnesses, and with `required = true` Codex does not start. Hook commands do expand it.
- Codex skips an untrusted hook without a message (EVD-039). The install guide needs the approval step and a check.
- PHASE-03: the result of `self-identify` has `applied` and `agent` (the caller's `list-agents` entry); the design names the entry but no key. (decided)
- PHASE-03: an `ack` may name no delivery, or one twice; the design sets no lower bound. PHASE-04 must make one fact for a repeated ID. (decided)
- PHASE-03: `launch-id-from` reads the shape of a launch ID without a runtime directory, for `send`'s `to`. `parse-launch-id` uses it. (decided)
- PHASE-04: one input, `mail-received`, carries a request and a read-set struct that `mail` owns, instead of design §3's input for each type. A
  standing (`:live`, `:retired`) replaces `stored-launch` there, because `mail` may not import `decide`. (decided)
- PHASE-04: the new IDs for a notice are minted for every undelivered delivery, also when no notice follows. The rule stays in the core. (decided)
- PHASE-04: `inbox` keeps the order of the read. SQL sorts and limits by `sent_at`, and the core has only its text. (decided)
- PHASE-04: the 960 KiB is the whole answer line without its line ending, counted with `more` as `false`, so at most one byte is unused. (decided)
- PHASE-04: `status` is the sender's: a message that the caller only received gives `not-yours`, as brief §4 says "for a sent message". (decided)
- PHASE-04: after a claim that applies, `claim_age_s` in the result is 0. `ack` answers each distinct ID once. (decided)
- PHASE-05: the mailbox tests are a third suite, `:mail`, and a gate part `test-mail` beside `test-broker`, whose 17 s set the gate's length.
  docs/development.md foresaw one. (decided)
- PHASE-05: the new IDs come from PostgreSQL's `gen_random_uuid()`, in the transaction where the input is built. (decided)
- PHASE-05: `list-agents` and `status` answer in the order of the launch ID and of the delivery ID; the design sets none. (decided)
- PHASE-05: `follows` may name a stranded notice that the caller received: it is a message the caller received. No test depends on it. (decided)
- PHASE-05: a name is reused if a live launch of any project holds it, as a launch's name is not bound to a project. (decided)
- PHASE-05: a name held by a live launch of another project answers `name-reused`. Design §3 says "a live launch", of no project, so a test now fixes it. The
  answer has the name only, yet tells the sender that some project has a live launch of that name. Open for the user. (decided, reported)
- PHASE-05: PostgreSQL's text of a failed check can put mail text into the log. Only a fault in the broker reaches it: RSK-003. (deferred)
- PHASE-06: the begin and end lines carry the delivery ID. With one fixed line, a text could hold its own end line; the broker mints the ID after the text
  is written. For `/audit`: design §4 says "fixed delimiters". (decided)
- PHASE-06: a request whose line is over 1 MiB fails at once with `too-long`. Sent, it would end the connection at every attempt, for the other requests too. (decided)
- PHASE-06: a tool checks its input (unknown, missing, wrong type) before it sends. Not every harness does, and a field `id` or `type` would change the
  request. The limits are only told in the descriptions: the broker enforces them. (decided)
- PHASE-06: an inbox entry that the client does not know is shown as one line of JSON, so that a newer broker hides no mail. (decided)
- PHASE-06: after `no-answer`, design §4 tells the agent to check `postal_status` or `postal_inbox`. That settles a `reply` (is its delivery still pending?), but not a
  `send`: the agent never got the message ID. The texts follow the design. For `/audit`. (reported)
- PHASE-07: an unknown tool, and a call without a name, are results with `isError` too. MCP would allow a protocol error, but EX-1 wants the agent to
  read it. Only an unknown method or a message that is no request gets one. (decided)
- PHASE-07: the server answers with any protocol version that the client names, as the spike did: it uses only what all versions have. (decided)
- PHASE-07: the server sets no limit on a line from the harness, its own parent. A call over 1 MiB then fails with `too-long`; with the limit of
  `lineSplitter` the server would ignore everything after it. (decided)
- PHASE-08: pi's extension connects at `session_start`, not when it is loaded, and closes at `session_shutdown`. pi's documentation says that a factory
  may run without a session and must open no socket. EX-1's two-load case therefore starts a session in each load. (decided)
- PHASE-08: the extension repeats its report until the broker has it. One report fails after 15 s, and pi, unlike a hook on each prompt, makes no other, so a
  broker that came later would never know the conversation. A refusal or the end of the session ends it. (decided)
- PHASE-09: the hook's 1 s counts from the start of its process and covers its input too, not only the report. Otherwise an input that stays open, or a late
  one before a silent broker, would hold the prompt for longer. The hook prints nothing, also to standard error. (decided)
- PHASE-10: Claude's server is in a third fragment, `harness/claude/claude.json`, named after the file it goes into. The guide adds it with `claude mcp add-json`, since
  a running Claude writes to that file too. (decided)
- PHASE-10: the host gets `~/.local/lib/postal` as well. DEC-016 and CHR-010 speak of the jail home only, but an unjailed Claude or Codex runs the same paths. For
  `/audit`: DEC-016's text. (decided)
- PHASE-10: VT-1's test also runs the postal hooks and both server commands from a home laid out as installed, beyond the text check that the plan asked for. (decided)
- PHASE-10: Codex's hooks stay in `config.toml`, as EX-2 says, although both real homes also have a `hooks.json`: Codex then shows a warning at each start, and runs both
  (EVD-040). Moving them into `hooks.json` would end the warning and change EX-2. Open for the user. (reported)

## Workers: PHASE-02 and PHASE-03

| Task | Worker | Outcome |
|---|---|---|
| 02 contract tests | Sonnet, 92k tokens, 5.5 min | Accepted with a small tidy. One isolated case for each constraint. |
| 02 migration and writers | the orchestrator | The SQL was taken from the design by a script. A brief would have cost more than the work. |
| 03 tests and 139 examples | Sonnet, 164k tokens, 9 min | Accepted with one lint fix. It proved its own tests with a throwaway implementation and mutations. |
| 03 implementation | pi `implement`, $0.07, 2 min | Accepted with small tidies. A fixed interface file was enough of a brief. |

## Workers: PHASE-04

| Task | Worker | Outcome |
|---|---|---|
| contract tests | Sonnet, 198k tokens, 14 min | Accepted. Mutations proved its tables. One gap: no row where a repeated ID is not adjacent. |
| implementation | pi `implement`, $0.10, 3.6 min | All tests passed at first hand-back. Reading it found a wrong order for a repeated `ack` ID, and an inbox that encoded the whole prefix again for each count, although the brief said once. The orchestrator fixed both, after a red test for the first. |

## Workers: PHASE-05, first part

| Task | Worker | Outcome |
|---|---|---|
| process tests of EX-2 | Sonnet, 276k tokens, 18 min | Accepted. All 21 passed against the wiring at the first run, and caught every mutant. The orchestrator added odd text to the `send` retry, and two tests of EX-1. |
| reads and wiring | the orchestrator | About 200 lines, mostly the transaction and the lock. Written in a scratch copy while the tests were red. |

24 mutants in a scratch copy were all caught: the caller taken from elsewhere, reads before the lock, another project's launches, no record read, undelivered mail not read, and others.
A trap: a file restored with its old modification time is not compiled again, so the last mutant stays. Touch it.

## Workers: PHASE-05, second part, and PHASE-06

| Task | Worker | Outcome |
|---|---|---|
| 05 tests of EX-3, EX-4, EX-6 | the orchestrator | About 200 lines on known helpers. All passed against the finished wiring; 28 mutants were all caught. |
| 06 `connection.test.ts` | the orchestrator | 10 tests red against stubs. A mutant showed that one did not wait for the client to see the lost connection; fixed. |
| 06 `tools.test.ts`, `inbox-text.test.ts` | Sonnet, 83k tokens, 6 min | Accepted unchanged: 360 cases from tables, red against stubs, proved with a throwaway implementation. |
| 06 `connection.ts` | pi `implement`, $0.04, 1.7 min | Accepted unchanged. |
| 06 `tools.ts`, `inbox-text.ts` | pi `implement`, about 2 min | All tests passed at first hand-back. Reading it found one type written twice, a schema copied for nothing and vague descriptions. The orchestrator halved the checking code and rewrote the descriptions. |

Stubs with the real signatures let the tests be type-checked and fail at assertions before any code exists.

## Workers: PHASE-07 and PHASE-08

| Task | Worker | Outcome |
|---|---|---|
| 07 `mcp/server.test.ts` | Sonnet, 97k tokens, 6.5 min | Accepted with one comment moved. 24 tests; one found a fault in the orchestrator's code (a bad `method` without an ID). |
| 08 `harness/pi/postal.test.ts` | Sonnet, 73k tokens, 13 min | Accepted; only formatting changed. 29 tests; one gave a better text for a call after the shutdown. Three minutes of each red run are 8 s waits. |
| 07 `mcp/`, `tests/mcp.test.ts`; 08 `harness/pi/postal.ts`, `tests/blanking.test.ts` | the orchestrator | 170, 130, 80 and 60 lines, written while the two Sonnets ran side by side. A brief would have cost more. |

The scratch directory is shared: one worker deleted a directory there that had the orchestrator's name for its own. Give each worker a directory.

Checked with the real programs, isolated homes and no model call: Claude Code 2.1.353 connects to the MCP server (`claude mcp list`), and pi 1.10.0 loads
the extension, then reports and leaves one connection after a start, `new_session` and a reload (which PHASE-01 had not observed).

## Workers: PHASE-09 and PHASE-10

| Task | Worker | Outcome |
|---|---|---|
| 09 hook and its tests | the orchestrator | 30 and 130 lines. 8 mutants; one, a hook that always waits out its limit, was caught only after the tests compared with a clock process. |
| 10 fragments, tests, guide, real-harness check | the orchestrator | Each step depended on what the last one showed, so a brief would have cost more. |
| 10 VA-2, review of the guide | Sonnet, 75k tokens, 2 min, read-only: it had to read scripts in `~/flakes`, which pi cannot see | 8 findings, none severe. Accepted: homes without the files, the order for a host without an install, layout of pi's file, the lines of a Codex hook, the code `RV`, other jail homes. Rejected: a guard for each Codex part (the guide says what it skips). One was already shown by EVD-040. |

## Install (PHASE-11), 2026-12-20

Installed at 094478f. The user was away and asked the seat to run the switch too.

- **Broker:** Home Manager generation 939 to 940. Active; `schema_migrations` holds 1 and 2. Only `postal-broker` restarted. The switch also
  built the user's uncommitted `~/flakes` edits: formatting, and yazi's `restore` plugin removed.
- **Lock:** `nix flake update postal` also moved `emacs/emacs-overlay`. Only postal's pin was kept.
- **Homes:** postal's files in the host's home and `agent`; pi pins in all three homes; Claude and Codex entries in both. Each diff only added
  postal's entries or changed the pin. A second merge of the Claude hooks and of Codex's file changed nothing. Copies end in `.pre-postal-094478f`.
- **`node`:** a clean login shell on the host finds 26.15.0.
- **Headless starts from inside the seat's session:** Codex starts with `required = true`, on the host and jailed, and calls the tool; so do Claude on
  the host and pi jailed. Each call answered "no socket for postal", as a nested start must (DEC-003). So mail over the installed files is not shown yet.
- **Not run:** Claude jailed and pi on the host, because their logins have expired.

Left, with the user: logins, approval of the Codex hooks, and checks 10 to 17 of the phase sheet, from fresh terminals.

### Checks by hand, 2026-12-21

The user prompted the agents for checks 10 to 12 and the first pair of 13. The seat then drove the open sessions with `zmx send` and read them with
`zmx history --screen`. Evidence: the broker's journal and the `postal` database.

- **10, pass, all seven starts.** Each shell has a blank `POSTAL_SOCKET`; each claim answered `"applied":true` and showed in the list. Names
  were reused once a launch retired (`evidence=process-ended`), as designed. Two starts that are not postal's gave no mailbox, as designed:
  `pox` (the user's nushell jail, no postal launch), and `jailed-pi-research` started bare. It has no shorthand that wraps it in `zmx-new`, and
  postal registers only inside a zmx session (`launcher/postal-launch.ts`, `ZMX_SESSION`). `zmx-new jailed-pi-research` registered. The phase sheet
  and the install guide list it as a plain start: fix for audit.
- **11, pass: Claude, Codex (through the hooks), pi.** After `/clear` or `/new` the broker logged `conversation-changed`, the old claim was
  gone and the new one applied to the new conversation.
- **12, pass.** Broker stopped 08:05:17, started 08:05:25. The agent sent while it was down; one `send` request, one result; `messages` and
  `deliveries` 1 to 2, the pending message kept.
- **13, unjailed, pass:** Claude to Codex, pi to Claude, pi to Codex. Each reply arrived and `follows` the message it answers. Claude (Haiku)
  first gave `postal_reply` a message ID, then the delivery ID: the two IDs are easy to confuse (for audit).
- **15, pass.** `postal_send` to `human`: `human-unavailable: the human mailbox arrives with the CLI`; no message stored.
- Codex shows its startup warning about hooks in both `hooks.json` and `config.toml` (open with the user since PHASE-10); both run.
- **13, jailed, pass:** `jcl` (postal.11), `jcx` (postal.12), `jpi` (postal.13), each pair both ways; jailed to unjailed: `jcx` and postal.8.
  Each reply `follows` its message. A send to a bare name (`postal.12`) was refused, `bad-message: bad value in field: to`, and nothing was
  stored; the agent then used the launch ID. The error does not say that `to` takes a launch ID (for audit).
- **17, pass:** in `jcl`, `jcx` and `jpi`, `/run/postal` holds only `postal.sock`, and `find /` finds no other postal socket. Each inbox held
  only its own deliveries.
- **14, pass.** `jcl` sent to `jpi`; the seat quit `jpi` before it read. Journal: `launch-retired … process-ended`, `delivery-stranded`,
  `notice-sent`; `jcl`'s inbox showed the stranded notice naming the message and the retired launch.
- `jcx` also warns of 5 settings it ignores in the jail home's `config.toml` (`exec_policy` and others): the user's, not postal's.
- **16, pass.** Broker stopped 08:20:30. The user started `codex` (postal.13) and `jcx` (postal.14): both started, `/mcp` showed `postal`
  connected with 7 tools. Broker started 08:20:54; it registered both launches from their registration files and took their conversations;
  `postal_list_agents` worked in both.
- **18:** `just gate` and `~/flakes` `just test` passed after the install (above); only notes changed since.

All checks of PHASE-11 pass. For audit: the bare `jailed-pi-research` start in the checklist and guide, the `to` error text, the two IDs of
`postal_reply`, and the Codex hooks warning (open with the user).

## Audit (RV-032), 2026-12-21

User rulings at audit:
- F-14: mail across projects is allowed by launch ID; discovery stays per project. The non-goal becomes "cross-project discovery".
- F-8: postal's Codex hooks move into `.codex/hooks.json`, beside the user's zmx-state hooks; the warning then ends.
- The fix-now findings are fixed now, by one sub-orchestrator charter, before reconcile.
- Fix-now batch: 4415b78, 22ea05e, f4ab451 (sub-orchestrator; gate 22 s). Pushed at 3d4e8a9 and installed: postal's files in `~` and
  `agent` (COMMIT 3d4e8a9), Codex hooks merged into both `.codex/hooks.json` and the ten old lines removed from both `config.toml` (a second
  merge adds nothing; copies end `.pre-postal-3d4e8a9`), pi pins moved in the three homes. The broker still runs 094478f: F-10 and F-19
  reach it with the next broker upgrade. F-8 waits for the user to approve the moved hooks once per home.
- Broker upgraded to 3d4e8a9 (user consent, 2026-12-21): `~/flakes/flake.lock` postal node only (the update also moved another input; put
  back), Home Manager 940 to 941, `postal-broker` restarted, migrations 1 and 2. Live check: a send to a bare `postal.12` answers
  "bad value in field: to: a launch ID from list-agents, like postal.12@…" (F-10).
