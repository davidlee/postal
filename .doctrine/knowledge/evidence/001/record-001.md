**Setup.** codex-cli 0.177.3, `codex --no-daemon`, on the host. Scratch `CODEX_HOME` with the user's own ChatGPT login, model
`gpt-6-luna`. Probe hooks and the stdio MCP stub from `spikes/codex/`. All times UTC, 2026-12-15.

**Method.** The stub broker sent a wake; the stub ran `codex queue`. "New turn" is the `UserPromptSubmit` whose prompt holds
the marker `[postal:<id>]`. Window for a failure: at least 60 s.

| run | marker | queued | new turn | delay |
|---|---|---|---|---|
| stub, no daemon | `22a33c3b` | 03:57:36.253 | 03:57:44.524 | 8.3 s |
| stub, no daemon, clean config | `9791ef10` | 04:34:34.257 | 04:34:43.306 | 9.0 s |
| host shell | `manual-1` | 03:57:55.365 | 03:58:04.442 | 9.1 s |
| host shell, `--resume` | `manual-2` | not logged | 03:58:14.442 | about 1.9 s, noted during the trial; not checkable |
| stub, daemon running | `a37f4303` | 04:03:24.422 | 04:03:34.454 | 10.0 s |
| busy turn | `2dcecd80` | 03:59:14.285 | 04:00:12.054 | 0.2 s after the turn ended |
| after Esc | `2fbb1bd0` | 04:01:19.040 | 04:03:09.818 | no turn in 75 s; ran 0.3 s after the user's next turn ended |

With `--resume` the command also warned: "message was queued, but could not resume thread …: start a local daemon or specify a
server with --remote". With a daemon running, the hooks still reported on the TUI's launch socket, so the TUI ran the turn.

**Verdict: works**, for an idle session. Two limits: `ok` from the queue command does not mean a turn will start, and an
interrupted session does not wake until the user acts.

**Caveat.** All runs but `9791ef10` also read the real `~/.codex/config.toml` as project config, because `$HOME` is a git repo.
The clean run shows that this did not cause the wake.
