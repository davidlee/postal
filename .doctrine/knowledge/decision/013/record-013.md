Decided by the user, 2026-12-18, in the SL-004 design (inq-1). Amended by the user, 2026-12-18, after the sufficiency review: the
runner's environment order, and a silent decline. Reconciled 2026-12-19 (SL-004 RV-030 F-6): the decline names the broker's rule for
the runtime directory, `POSTAL_RUNTIME_DIR` if set and not empty, else `XDG_RUNTIME_DIR/postal` (`POSTAL_RUNTIME_DIR` alone is
enough), as design §2 and `launcher/postal-launch.ts` do; the stub moved to `launcher/postal-launch.ts`.

```
postal-launch HARNESS [--jail-path DIR]
  success: stdout POSTAL_SOCKET=..., POSTAL_RUN=..., POSTAL_LAUNCH_DIR=...; exit 0
  declined (step 1: not under zmx, no runtime directory by the broker's rule, or POSTAL_SOCKET set): no output; exit 1
  failed (a later step failed or timed out): empty stdout, one stderr line "postal: no messaging: <why>"; exit 1
  usage error: exit 2

postal-run HARNESS COMMAND...   (POSIX sh)
  run postal-launch with postal-run's own environment, unchanged;
  read its output as KEY=VALUE lines, no eval;
  exec COMMAND in every case, with POSTAL_SOCKET and POSTAL_RUN removed, then set from that output on success
```

- **Order matters.** Step 1 of SL-003 design §2 tells a nested start by `POSTAL_SOCKET` set but blank (DEC-003). postal-run must not
  remove the variables before postal-launch reads them, or a nested harness registers over the main run. It removes them only from
  the harness's environment. The stub does the same (`tests/launcher.ts`: it tests `process.env`, and strips the variables from the
  environment it passes on).
- **A decline is silent.** Outside zmx, and for a nested start, there is nothing to report: a line there would print at every jail
  started outside zmx and every nested start, and hide DEC-014's one intended warning. The stub is silent there too.
- If `postal-launch` cannot be run (missing from PATH), postal-run treats it as a failure and still execs COMMAND.
- `--jail-path` makes the launch `jailed`, reports the socket path as the jail sees it, and checks the length on both sides. Without it
  the launch is `unjailed`.
- `postal-launch` is a child of the session process, which SL-003 design §2 allows (the launcher or an ancestor).
- Steps 1-4 of SL-003 design §2 are unchanged.
