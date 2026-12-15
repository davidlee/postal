**Setup.** pi 1.10.0 in the real `jpi` jail, with `spikes/pi/postal-probe.ts` loaded by `-e`. The probe socket was mounted
read-only at `/run/postal` by a temporary `flake.nix` edit, since reverted. All times UTC, 2026-12-15.
Launch pi-3.

**Switches** (connections 5 and 8 to 12): one `/new`, three `/resume`, one `/fork` (03:53:32). Each gave `session_shutdown`
with its reason, then a new `hello` with the new session id within about 0.1 s. A wake after `/resume` worked (`27c9b356`).

**Esc**

| scenario | events | afterwards |
|---|---|---|
| streamed response, 03:45:04 | `turn_end` `aborted`, `agent_settled` `aborted: true` | quiet for 94 s; the next turn settled with `aborted: false` |
| tool call, 03:46:59 | the same | quiet for 138 s; the same control |

The session file agrees (`stopReason: aborted`).

**Not tested:** an approval dialog. None appears in the log, and whether pi ever shows one was not recorded.

**Verdict.** Switches and interrupts are reported, with the right id.
