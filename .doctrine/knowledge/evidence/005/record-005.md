**Setup.** pi 1.10.0 in the real `jpi` jail, with `spikes/pi/postal-probe.ts` loaded by `-e`. The probe socket was mounted
read-only at `/run/postal` by a temporary `flake.nix` edit, since reverted. All times UTC, 2026-12-15.

`reach.ts` makes one bounded connection attempt; exit 0 means connected and `hello` sent.

| from | time | exit |
|---|---|---|
| host, before | 03:44:05 | 0 |
| pi's shell tool, in the jail | 03:44:37 | 0 (broker connection 6) |
| host, after | 03:44:38 | 0 |

The extension itself connected from inside the jail in every pi launch.

**Verdict: reachable**, through a read-only directory mount.
