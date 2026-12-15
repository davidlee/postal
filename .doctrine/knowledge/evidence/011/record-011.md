**Setup.** 2026-12-15, UTC. pi 1.10.0, Claude Code 2.1.346, codex-cli 0.177.3 in `jpi`, `jcl` and `jcx`, built from postal's
`flake.nix` with the temporary mounts of SL-002 design section 2. Four launches were open on the host: `iso-1`, `iso-2`, `human`, `admin`.
`spikes/isolate.sh` ran from each harness's own `!` command, so no model was involved.

| pair | `iso-1` | `iso-2` | time |
|---|---|---|---|
| 1 | jpi | jcl | 09:31:46 |
| 2 | jcl | jcx | 09:43:57 |

In all four runs: the jail's own socket answered, and the broker logged that `hello` under the jail's launch. The four host paths
gave `ENOENT`. `find / -name probe.sock`, without `/proc`, listed only `/run/postal/probe.sock`. It could not read one directory,
`/run/systemd/resolve/netif`.

**Control.** The host reached all four sockets just before and just after each pair.

**Supports:** socket path, all three harnesses: verified.
