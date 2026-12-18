Decided by the user, 2026-12-18, in the SL-004 design (inq-5). Follows zmux, which ships harness/ and has its pieces merged into harness homes by hand (zmux README.md:239-242).

| harness | piece | in postal | installed into |
|---|---|---|---|
| Claude | SessionStart hook appending `export POSTAL_SOCKET=` to $CLAUDE_ENV_FILE | harness/claude/settings.json fragment | ~/.claude/settings.json and each Claude jail home |
| Codex | shell_environment_policy.set.POSTAL_SOCKET = "" | harness/codex/config.toml fragment | ~/.codex/config.toml and each Codex jail home |
| pi | extension that keeps POSTAL_SOCKET for the adapter, then blanks process.env | harness/pi/postal.ts | pi settings.json, host and jail |

docs/ gets an install section. Step 4 grows these pieces into the adapters and installs them the same way.