# A launch is registered by a file that its launcher writes, and retired when zmx no longer lists it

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
- **Retire.** The broker polls `zmx list`. A launch has gone when a successful list lacks its name, or shows the name with another pid or
  created. The broker then deletes the file and the directory. A failed list, or a session listed as `unreachable`, retires nothing.

**Effect on brief v0.1.** The admin socket no longer registers or retires launches. `postal cap` (step 5) is its only use. There is no explicit
retirement by the launcher, which refines DEC-001.
