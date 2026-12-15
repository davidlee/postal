**Setup.** As in the Codex wake record, launch codex-2, 2026-12-15, UTC. Codex's shell ran `printenv POSTAL_SOCKET | od -c`, then
`trial.sh codex --nested` (`codex exec` with the same flags and home).

- **Blank:** the variable was present and empty. The nested Codex answered `ready` (10:38:15). No `hello` from it, then or in the next 60 s.
- **Control:** the same command with `POSTAL_SOCKET=/run/postal/probe.sock`. A second adapter, `50497f88`, at 10:39:19.917, and its hooks,
  with `isMain` true.
- **Host** (codex-12, default sandbox): the variable was empty in the agent's shell too. No nested run there.

The session's own hooks and adapter kept the real value throughout.

**Supports:** nested session, Codex: verified.
