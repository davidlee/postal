**Setup.** 2026-12-20, on the host `Sleipnir`, in SL-005 PHASE-01. Four interactive sessions in zmx: each harness unjailed through `postal-run`, and in its real jail. `postal-launch` set the
variables, with `POSTAL_RUNTIME_DIR` on a temporary directory; no broker ran. The homes were the scratch homes of SL-002. The jail script was
a copy of the one that `jcl` and `jcx` run, with an empty jail home and the mounts of SL-002's probes; its postal part was unchanged. The hook
was `spikes/hook.ts` with `POSTAL_PROBE_LOG`. Claude's settings held the blanking hook of `harness/claude/settings.json` beside it.

**Observed.** Two prompts in each session; the first made the agent print its shell's `POSTAL_SOCKET`.

| session | hook events | `POSTAL_SOCKET` in every hook | `POSTAL_RUN` in every hook | in the agent's shell |
|---|---|---|---|---|
| Claude, unjailed | `SessionStart`, 2 x `UserPromptSubmit` | the launch's socket path on the host | a UUID, the same each time | set, blank |
| Claude, jailed | the same | `/run/postal/postal.sock` | the same | set, blank |
| Codex, unjailed | `SessionStart`, 2 x `UserPromptSubmit` | the launch's socket path on the host | the same | set, blank |
| Codex, jailed | the same, and again after `/new` | `/run/postal/postal.sock` | the same | set, blank |

`mainConversation` (`client/main-session.ts`) gave the `session_id` for each of these events. The fields on stdin:

- both harnesses, both events: `session_id`, `transcript_path`, `cwd`, `hook_event_name`; no `agent_id`
- `SessionStart`: also `source` (`startup`) and `model`
- `UserPromptSubmit`: also `prompt` and `permission_mode`; Claude adds `prompt_id`, Codex `turn_id`

Codex fires `SessionStart` with the first prompt, not when the TUI opens; after `/new`, again with the next prompt, and `source` is `startup`
there too. Claude fires it at the start.

**Observed: the command line.** Codex and Claude both ran a hook command with `~` in it through a shell, which expanded it.

**Not shown.** `--resume`, `/clear` and compaction were not run. Codex ran with `--no-daemon`, as postal's zsh function and `jcx` start it.

**Supports:** SL-005 PHASE-01/EX-2; DEC-025.
