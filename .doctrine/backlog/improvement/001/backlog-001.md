# Real launchers register launches with postal

The launchers in `~/flakes/agents` and zmux must register each launch with the broker, set `POSTAL_SOCKET`, mount the launch's socket
directory in its jail, and retire the launch when it ends. Today they do none of this.

SL-003 (launches and attachments) decides how, and tests it with stub harnesses. Step 4 of the v0.1 build order (mailbox, CLI and agent
tools) needs this first, because it runs in the real harnesses. The brief's build order did not name it. The user made it separate work
on 2026-12-16.

**What each launcher must do** (DEC-006 and DEC-009):

- Register only under zmx, with `XDG_RUNTIME_DIR` set and `POSTAL_SOCKET` unset. If it is set but blank, an agent started this harness.
- Create the launch's directory, then write the registration file in one step (write a temporary file and rename it).
- In a jail, mount only the launch's directory, read-only. Set `POSTAL_SOCKET` in every case.
- Start the harness even if any of this fails.
