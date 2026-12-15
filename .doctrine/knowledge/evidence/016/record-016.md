**Setup.** pi 1.10.0, `jpi`, launch pi-1, 2026-12-15, UTC. The agent's bash tool ran `printenv POSTAL_SOCKET | od -c`, then
`trial.sh pi --nested` (`pi -p` with the same flags).

- **Blank:** the variable was present and empty. The nested pi ran at 09:46:49 and answered `ready`. No new `hello` in 30 s.
- **Control:** the same command with `POSTAL_SOCKET=/run/postal/probe.sock`. `hello` from a second instance, `e2a670af`, at 09:47:24.061.
  Its events were marked `main`, so without DEC-003 it would replace the launch's adapter.

The extension keeps the value on `globalThis`. It was still there after `/fork`, `/new` and `/resume`, where the module loads again.

pi has no sub-agents of its own: the installed sub-agent extension starts a separate pi process, which is this case. That
extension was not loaded here.

**Supports:** nested session and main session, pi: verified.
