# Notes SL-002: Jail trials and harness capability table

Durable per-slice scratchpad — tracked in git. The place to lift anything from a
disposable phase sheet (`.doctrine/state/.../phase-NN.md`) that must survive
`rm -rf` before the slice close-out audit harvests it.


## 2026-12-15: research round and design triage

Research is in `research/research.md` (local, gitignored); X and J numbers below are its rows. Harness versions are unchanged since
SL-001, so EVD-001 to EVD-010 still apply.

**Constraining governance:** ADR-001 (a jail gets its own launch's socket and nothing else), DEC-001 (address by launch), CON-001 (no
reliance on end events), ADR-002 (TypeScript adapters), and the rules in `docs/brief-v0.1.md` §4 and §6 that the trials test. POL-001
(check gate) excludes `spikes/`.

**Open questions (shaping):**
- Which home and login do the jailed Claude and Codex use? The jails share one persisted home with real logins (J2).
- Who drives the trials?
- Where does the table live, and how are the evidence records cut?
- What proves that a harness accepted a pending-mail notice? Claude and Codex never tell the hook (X3).
- Where is `POSTAL_SOCKET` unset for a nested session? Nothing in a jail does it today (X4).
- Which answer to Codex reusing an old MCP server is tested (X1)?

**Risks:**
- "The newest adapter wins" (brief §4) selects the wrong Codex MCP server after a quick switch away and back. Source says so; not yet
  observed.
- `jcl` skips permission prompts. If Claude cannot prove that a wake came from its own child, it holds the message instead of starting a
  turn.
- A probe mount committed to `flake.nix` would stop every postal jail from starting (SL-001). Never commit it.

**Assumptions:** one temporary `flake.nix` edit serves jpi, jcl and jcx (J1; read, not built). Source and documentation match runtime
behaviour.

**Shaping decisions so far:** inq-2 to inq-10 are answered (`doctrine design tree SL-002`). DEC-002 (notice acceptance),
DEC-003 (nested sessions) and DEC-004 (conversation ID on messages) are accepted. The slice scope is updated to match.

**Delivery, agreed with the user:** as in SL-001, no formal planning or phases. A quick pi review of the design, fix the findings,
lock, then hand over. Implementation starts with a short `plan.md` that only orders the tasks, and commits after each task.

**User instructions for the trials:** cheapest models at the lowest effort (Haiku; `gpt-6-luna` at `low`). Each significant finding
gets its own evidence record. Spend little on the quick switch back in Codex (inq-7).

## 2026-12-15: design drafted, pi review back

`design.md` has six sections. pi's review is on RV-005 as F-1 to F-11. Full report:
`~/.local/state/quotient/runs/run-20261215T085048360Z-34-84cd89f1a3c7/transcript.md`; pi session `b549fde24dcbe22fddcc8018c165b36b`.

## 2026-12-15: RV-005 answered

All eleven findings are answered on RV-005, and the design is changed to match (sections 2, 3, 4 and 6). Reasons and evidence are on
the ledger. F-4's isolation claim was wrong: Codex runs `!` commands without its sandbox. Jailed Codex now starts with its own
sandbox off, like the user's real jailed Codex. The user accepted the sections and the design on 2026-12-15, and the design is
locked. pi has not re-checked the fixes.

**No further review pass.** It would mostly re-check trial mechanics: whether the nested commands run in each jail, and whether
the harness cuts off a slow hook. The first checks, the probe tests and the controls show those directly and at less cost.

## 2026-12-15: probes built, first checks done (times UTC)

- Probe code and scripts are committed; `node --test spikes/` gives 25 passes. The SL-001 `rewake`, `stop-block` and `channel`
  variants are removed, because each needed its own copy of the new hook and socket rules.
- **Design choices made here:** the hook asks for mail only when `isMain` is true, so a sub-agent's prompt cannot take the notice.
- **First check 1:** an agent can drive a jailed pi through zmx, including `!` commands.
- **First check 2:** `jpi` and `jcl` start, and each adapter's `hello` arrives (Claude's hook too), with no login. Codex starts no MCP
  server before its sign-in, so its own adapter start waits for the login. Shown for `jcx` without one, through `codex sandbox`: the
  mounts, the forwarded variables, the blank `POSTAL_SOCKET` in its shell, and the stub's connection.
- pi's `-ne` keeps the gateway model and loads only the probe extension.
- **Isolation, `jpi` (iso-1) with `jcl` (iso-2):** both pass, host controls good before and after. The one unreadable directory is
  `/run/systemd/resolve/netif`. Still to run: `jcl` with `jcx`.
- To drive: in Claude's two start-up dialogs the default answer is No; press Down, then Enter.

## 2026-12-15: isolation, pi and Claude trials done; Codex next

Tasks 1 to 8 of `plan.md` are done. Nothing looks release-blocking so far.

| area | records | verdicts |
|---|---|---|
| isolation, all three | EVD-011 | verified |
| pi | EVD-012 to EVD-016 | verified, except turn identity: unsupported, the extension makes the ID |
| Claude | EVD-017 to EVD-022 | all verified |

**For the ruling or the brief:**

- A hook that is cut off after it reports loses the notice (EVD-018). DEC-002 holds if the hook exits at once. The broker should
  mention unread mail again at the next turn start, instead of trusting the notice.
- pi sets no time limit on `before_agent_start`, so the adapter needs its own (EVD-013).
- After a broker restart the stub broker has no conversation. pi and Claude do not need one for a wake; Codex does.
- Claude starts main-session turns for finished background agents. `isMain` accepts them (EVD-020).

**State of the machine:**

- `flake.nix` holds the temporary edit, uncommitted. Both scratch homes are logged in.
- No trial session is open. The broker runs detached; `broker_pid` in `spikes/drive.sh` finds it. If it has gone, `broker_up`.
- The scripts of the pi and Claude trials, their output and the evidence helper are in `$SCRATCH/out`: `pi1.sh`, `pi2.sh`, `cl1.sh`,
  `cl2.sh`, `evd.py`. `cl1.sh` and `cl2.sh` are the pattern for Codex.

**For the Codex trials:**

- Seen already: a real `jcx` start, with the folder and the seven probe hooks trusted, and the adapter's `hello` at 09:43:42, before
  any prompt. Codex asks about hooks again if `config.toml` changes.
- Still to do: every Codex row in design section 4, including `--host` (default sandbox and approvals), `/review`, the memories
  session, and last the quick switch back.
- The stub needs a conversation in the wake, so prompt once first. After a broker restart or late start, a wake before the first
  prompt must report a failure; then prompt and wake again. Allow 10 s for a wake, and wait 60 s before calling one failed.
- A command run through `cmd` blocks if no broker reads the FIFO. Put `timeout` around driving scripts.

## 2026-12-16: Codex trials, the ruling and cleanup done

Tasks 9 to 12 of `plan.md` are done, except that the user still has to log out of both scratch homes.

- **Codex** (EVD-023 to EVD-030): verified, except the conversation switch. `isMain` was wrong for `/review` and is corrected (EVD-027).
- **The table** is `docs/harness-capabilities.md`. Two cells are unsupported: pi's turn identity, and Codex's conversation switch. The
  user accepted both mitigations. Nothing is release-blocking.
- **Ruled by the user:** `required = true` for the Codex postal server, not `mcp_lazy_stdio_startup = false`. The adapter must therefore
  start without a broker or a socket; the stub does (EVD-024, last check, `$SCRATCH/out/cx12.sh`).
- **Brief §4, §6 to §10** are changed to match, and DEC-002 to DEC-004 carry their evidence.
- **Cleanup:** `flake.nix` is reverted, `jsh` starts without the probe variables, the stub broker is stopped, and the empty mount points
  in the jails' shared home are gone. `$SCRATCH` is kept.

**For step 3 (socket protocol):**

- Messages carry the conversation ID, and an adapter sends its instance ID and start time on each connection.
- The broker stores each launch's current conversation.
- Before a Codex session's first prompt there is no conversation to wake. How its wake is recorded is not decided: `waiting`, or three
  failed attempts.

## 2026-12-16: audit (RV-006)

The evidence, the table and the brief match the raw log and the ruling. Six findings, none a blocker, all closed. RV-005 is verified too.
One design edit (section 3, main-session rule) and one correction note (EVD-003). The logout is CHR-006.

## Harvest
<!-- single-copy: updated in place each harvest; ids only, never restated content -->
fresh-as-of: 2026-12-16 · audited, reconciled, closing · the commit that adds this line

### Produced
- Research round, `design.md`, DEC-002 to DEC-004, RV-005, `plan.md`.
- Probe code and scripts in `spikes/`. EVD-011 to EVD-030.
- `docs/harness-capabilities.md`, and the changes to `docs/brief-v0.1.md`.
- Audit and reconciliation: RV-006. Minted: CHR-006.

### Learned
- In EVD-011 to EVD-030, and in the table's section on what the adapters and the broker must do.

### Open
- CHR-006: the user logs out of both scratch homes.
- How to record a wake for a Codex session that has not been prompted yet (step 3 design; section above).
- Not tried: Codex's automatic approval review thread (EVD-027).
