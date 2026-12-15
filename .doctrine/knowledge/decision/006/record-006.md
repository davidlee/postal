# A launch is registered by a file that its launcher writes, and retired when its process has ended

Decided by the user, 2026-12-16, in the SL-003 design (inq-3, inq-4 and inq-5).

```
$XDG_RUNTIME_DIR/postal/
├── registrations/<launch-id>.json     host only; written by the launcher
└── launches/<launch-id>/postal.sock   only this directory is mounted in the jail
```

- **Register.** The launcher creates the launch's directory, writes the file and sets `POSTAL_SOCKET`. The broker looks for new files about
  once a second, and opens the socket in the launch's directory. This works the same if the broker starts later.
- **Register again.** When another harness starts in the same session, the launcher rewrites the file. The broker rereads it whenever an
  adapter connects, so the new facts are in place before the new harness reports anything.
- **Retire.** Once a second the broker looks in `/proc` for the process that zmx started for the session. The registration says which: its pid,
  its start time and the boot. When that process has gone, the broker deletes the file and the directory. If the broker cannot tell, it
  retires nothing.

**Retirement changed 2026-12-16** (user, on RV-007 F-9). The broker was to poll `zmx list`. But `zmx list` (1.0.2) deletes a session's socket
by name when a connection is refused, and a session that is just starting refuses connections for a moment. A trial reproduced it. Such a
session can never be attached again. Trials also showed that the process ends with its session, and that it stays when the zmx daemon hangs.
One difference: a process that ignores the hangup signal can outlive a crashed zmx daemon, and its launch then stays live. The launcher still
runs `zmx list` once, to find its launch ID.

**Effect on brief v0.1.** The admin socket no longer registers or retires launches. `postal cap` (step 5) is its only use. There is no explicit
retirement by the launcher, which refines DEC-001.
