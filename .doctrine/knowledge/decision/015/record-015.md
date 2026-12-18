Decided by the user, 2026-12-18, in the SL-004 design (inq-5). Follows zmux, which ships harness/ and has its pieces merged into harness homes by hand (zmux README.md:239-242). Install targets named by the user, 2026-12-18, after the sufficiency review.

| harness | piece | in postal | installed into |
|---|---|---|---|
| Claude | SessionStart hook appending `export POSTAL_SOCKET=` to $CLAUDE_ENV_FILE | harness/claude/settings.json fragment | host `~/.claude/settings.json`; jail home `agent` |
| Codex | shell_environment_policy.set.POSTAL_SOCKET = "" | harness/codex/config.toml fragment | host `~/.codex/config.toml`; jail home `agent` |
| pi | extension that keeps POSTAL_SOCKET for the adapter, then blanks process.env | harness/pi/postal.ts | pi `settings.json`: host; jail homes `agent` and `agent-research` |

**Install targets: 7 config files in 5 homes.** Jail homes are shared by profile, not one per jail
(`~/flakes/agents/jailed-agents.nix:314-332`, under `~/.local/share/jail.nix/home/<name>`): `agent` serves the pi, Claude, Codex,
shell and eca jails; `agent-research` serves `jailed-pi-research`. The shell and eca jails therefore get the blanking config too, which
is harmless. Declared jails have ephemeral homes and no postal (DEC-014). How the pi extension reaches a jail home, where a host repo
path is not visible, is SL-004 inq-9.

docs/ gets an install section. Step 4 grows these pieces into the adapters and installs them the same way.
