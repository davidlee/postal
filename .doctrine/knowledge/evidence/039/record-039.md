**Setup.** 2026-12-20, on the host `Sleipnir`, in SL-005 PHASE-01. `codex exec` on the host, in SL-002's scratch home, with one extra `UserPromptSubmit` hook given by `-c`. The hook wrote a line to a file.

| run | hook ran |
|---|---|
| the new hook, normal start | no; the turn completed, and the whole output named no skipped or untrusted hook |
| the same command form, `--dangerously-bypass-hook-trust` | yes |

The home's own hooks, trusted in SL-002, ran in both. Their trust is a `trusted_hash` for each hook in `[hooks.state]`, keyed by the config file's path,
event and position. Editing the script that the command names (`spikes/hook.ts`) did not need new trust.

**Inferred.** Postal's two Codex hooks do nothing in a home until its user approves them once in the TUI, and again if the command changes. Until then
Codex conversation reports are missing without an error. The install guide should have that step and a check.

**Not shown.** The TUI's approval prompt was not seen here: the hooks in the scratch home were trusted already.

**Affects:** SL-005 PHASE-10/EX-3 (the guide) and PHASE-11 (the homes).
