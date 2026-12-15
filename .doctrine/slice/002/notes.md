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

## Harvest
<!-- single-copy: updated in place each harvest; ids only, never restated content -->
fresh-as-of: 2026-12-15 · design locked · 32c9817

### Produced
- Research round (`research/research.md`, local and gitignored) and the design triage above. No code changed, so the gate was not run.
- `design.md`, DEC-002, DEC-003, DEC-004, RV-005. The slice scope and selectors are updated.

### Learned
- Nothing recorded yet. The findings come from source and documents; the trials turn them into evidence records.

### Open
- Next: no formal plan or phases. The implementing agent writes a short `plan.md` that only orders the tasks, then commits after
  each task. The user logs in to both scratch homes after the first checks pass.
- DEC-001, CON-001: the trials test what each harness reports at switches and turn starts.
- `docs/brief-v0.1.md` §4 (newest adapter wins) and §6 (accepted notices) may need a change after the trials.
