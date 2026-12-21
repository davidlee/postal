The user agreed on 2026-12-21, in the SL-006 design (inq-12). This adds a case to DEC-027: an adapter that cannot tell whether a wake took effect says so, with a reason. The attempt then ends at once as `uncertain` and is never repeated.

| Adapter | `requested` | No effect, so retry | `uncertain` |
|---|---|---|---|
| Claude | The inbox took the whole post | No inbox variable, or it cannot connect | The connection fails or stalls after the post began |
| Codex | `codex queue` exits 0 | It cannot start, or exits 1 | It is killed, or passes the adapter's own limit of 25 s |
| pi | `sendMessage` returns | It throws | Never |

**`CODEX_HOME`** joins `env_vars` in `harness/codex/config.toml`, so that `codex queue` finds a session with another home.

**A limit that stays.** `requested` does not prove that a turn started: Claude can drop a post without a sign (EVD-041), and Codex can exit 0 with no turn (EVD-028). No state is added for this. The mail stays pending, is mentioned at the next turn, and stops holding back later wakes after 10 minutes. The release checks must catch a changed Claude format.

**Evidence.** Checked on 2026-12-21 with codex-cli 0.177.3, a scratch `HOME` and no login. A variable named in `env_vars` reaches the MCP server when set, and is left out when unset; the server starts either way. `codex queue` exited 1 for an unknown thread ID and for an unknown name.

**Assumed:** exit 1 always means that nothing was queued. Only those two failures were tried.