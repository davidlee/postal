**Setup.** pi 1.10.0 in the real `jpi` jail, with `spikes/pi/postal-probe.ts` loaded by `-e`. The probe socket was mounted
read-only at `/run/postal` by a temporary `flake.nix` edit, since reverted. All times UTC, 2026-12-15.

| check | marker | sent | first seen |
|---|---|---|---|
| idle, `followUp` | `f940b75a` | 03:39:56.885 | `before_agent_start` (`messageType: custom`) at 03:39:56.886; settled 57.684 |
| idle, after `/resume` | `27c9b356` | 03:52:51.903 | `before_agent_start` at 03:52:51.904 |
| busy, `followUp` | `0d854440` | 03:41:56.888, during `sleep 31` | model request 4 (03:42:24.555), after both commands and the reply |
| busy, `steer` | `9b5a6de0` | 03:43:08.386, during `sleep 32` | model request 2 (03:43:34.909), before the second command |

**Verdict: works**, in an idle session and after a conversation switch.
