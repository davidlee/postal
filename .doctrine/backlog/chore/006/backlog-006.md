# CHR-006: Log out of both scratch harness homes from the jail trials

Left over from the jail trials (SL-002, RV-006 F-5). On 2026-12-16 both scratch homes still held live logins. Only the user can do this:

```sh
CLAUDE_CONFIG_DIR=~/.local/state/postal-spikes/claude-home claude   # /logout
CODEX_HOME=~/.local/state/postal-spikes/codex-home codex logout
```

Done when `codex login status` says that it is not logged in, and `claude-home/.credentials.json` is gone. The rest of
`~/.local/state/postal-spikes` is kept.
