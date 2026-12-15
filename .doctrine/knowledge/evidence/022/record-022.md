**Setup.** As in the Claude wake record, launch claude-1, 2026-12-15, UTC. Claude's Bash tool ran `printenv POSTAL_SOCKET | od -c`, then
`trial.sh claude --nested` (`claude -p` with the same flags).

- **Blank:** the variable was present and empty. The nested Claude answered `ready` (09:58:22). No `hello` from it, then or in the next 30 s.
- **Control:** the same command with `POSTAL_SOCKET=/run/postal/probe.sock`. A second adapter, `c8ce649b`, at 09:58:55.844, and its hooks,
  with `isMain` true.

The session's own hooks and adapter kept the real value throughout.

**Supports:** nested session, Claude: verified.
