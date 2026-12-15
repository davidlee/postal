**Setup.** codex-cli 0.177.3, `codex --no-daemon`, on the host. Scratch `CODEX_HOME` with the user's own ChatGPT login, model
`gpt-6-luna`. Probe hooks and the stdio MCP stub from `spikes/codex/`. All times UTC, 2026-12-15.
Launches codex-3 (boundaries) and codex-4 (approval dialog).

**End identity.** `Stop` carried the session and turn id of `UserPromptSubmit` in every turn, also after `/new` and `/resume`.

**Esc.** A normal control turn in the same session logged `Stop` each time.

| scenario | `Interrupt` | `Stop` |
|---|---|---|
| streamed response, 04:18:05.551 | within 10 ms of the transcript's `turn_aborted` | none in 100 s |
| running command, 04:20:06.187 | the same | none in 86 s |
| approval dialog, Esc at 04:35:04.361 | 04:35:04.457; `turn_aborted` .461; the command did not run | none in 92 s |

**Switches.** `/new` at 04:22:29: `SessionStart` (`startup`) came with the next prompt, at 04:23:56. `/resume` at 04:24:10:
`SessionStart` (`resume`) came with the prompt, at 04:24:27. The old thread's `SessionEnd` (`other`) came 60 s after the
switch. A new MCP child connected at the moment of each switch, but it does not know its thread id. The old child stayed
connected for 60 s.

**Corrected by EVD-024 (2026-12-15).** By default Codex starts no new MCP child at a switch until the agent calls one of its tools. The child seen
here probably started because this stub offered no tools.

**Extra threads.** At 04:17:49 a memory-consolidation thread fired `SessionStart` and `UserPromptSubmit` on the launch
socket and replaced the saved thread id. Its `transcript_path` was null and its `cwd` was under `memories_v2`. The memory
feature was on through the leaked `~/.codex` project config.

**Verdict.** Interrupts are reported. Switches are reported late. The latest `SessionStart` is not a safe source for the
user's current thread.
