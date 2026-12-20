# EVD-040: With the fragments as shipped, real Claude and Codex use postal's server and hook, jailed and unjailed

**Setup.** 2026-12-20, on the host `Sleipnir`, in SL-005 PHASE-10. The method of PHASE-01: interactive sessions in zmx with the scratch homes of SL-002, unjailed
through `postal-run`, and in copies of the scripts that `jcl` and `jcx` run, with an empty jail home. `POSTAL_RUNTIME_DIR` was a temporary directory. The package (`npm pack`) was
unpacked at `.local/lib/postal` in two temporary homes. `harness/claude/settings.json`, `harness/claude/claude.json` and `harness/codex/config.toml` were added
to the scratch homes by the commands of `docs/install.md`. The broker was one of our own, on the throwaway cluster.

**Observed.**

| | Claude, unjailed | Claude, jailed | Codex, unjailed | Codex, jailed |
|---|---|---|---|---|
| `/mcp`, no broker | connected, 7 tools, source "User MCPs" | not run | connected, 7 tools (`required = true`) | connected, 7 tools (`required = true`) |
| `postal_self_identify` once a broker ran | applied | applied | applied | applied |
| the broker's `conversation` of the launch | set | set | set | set |
| `POSTAL_SOCKET` in the agent's shell | not looked at | not looked at | set, blank | set, blank |

- The unjailed sessions were started without a broker. The broker started afterwards, and their calls then worked in the same session.
- The jailed Codex sent a message to the jailed Claude, which read it and replied. Both are in the database; the reply was pending, as Codex was not told to read it.
- Codex asked for the approval of new hooks at its start: "Hooks need review: 2 hooks are new or changed", with the choices "Review hooks", "Trust all and continue" and
  "Continue without trusting (hooks won't run)". Trusting wrote the hashes to `config.toml`. The jailed Codex, with the same file, did not ask again.
- With a `hooks.json` beside `config.toml`, Codex loads both and shows a warning: "loading hooks from both ...; prefer a single representation for this layer".
- Without the install, `codex exec` ends with "required MCP servers failed to initialize: postal", and the hook command exits 1.

**Observed: Codex runs a hook in a login shell.** In the first unjailed session the hook ended with code 127, "Hook failed", and the claim then gave `applied: false`. The
temporary home had no `.nix-profile`, and the login shell had set `PATH` from the home, so it found no `node`. With that link in place the next prompt's hook ran, and
the claim applied. So `node` must be found by `$SHELL -lc`, not only in Codex's own `PATH`.

**Not shown.** The installed jails `jcl` and `jcx` themselves, with the real jail home; a conversation switch; pi (EVD-034).

**Supports:** SL-005 PHASE-10/EX-1, EX-2 and EX-3; EVD-024, EVD-037, EVD-038, EVD-039.
