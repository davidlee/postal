Decided by the user, 2026-12-18, in the SL-004 design (inq-1).

```
postal-launch HARNESS [--jail-path DIR]
  success: stdout POSTAL_SOCKET=..., POSTAL_RUN=..., POSTAL_LAUNCH_DIR=...; exit 0
  no messaging: empty stdout, one stderr line "postal: no messaging: <why>"; exit 1
  usage error: exit 2

postal-run HARNESS COMMAND...   (POSIX sh)
  unset POSTAL_SOCKET POSTAL_RUN; read postal-launch output as KEY=VALUE lines, no eval; export the two; exec COMMAND in every case
```

- `--jail-path` makes the launch `jailed`, reports the socket path as the jail sees it, and checks the length on both sides. Without it the launch is `unjailed`.
- `postal-launch` is a child of the session process, which SL-003 design §2 allows (the launcher or an ancestor).
- Steps 1-4 of SL-003 design §2 are unchanged.