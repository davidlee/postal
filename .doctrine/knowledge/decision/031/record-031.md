The user agreed on 2026-12-21, in the SL-006 design (inq-10). Example: `POSTAL_SEND_CAP=10 claude`.

- `postal-launch` reads the variable and writes an optional field to the registration file. The version stays 1, because the broker ignores fields it does not know.
- A value that is not a whole number from 1 to 1000 gives a warning, and the launch gets the default.
- An agent cannot raise its own cap from its shell: a harness started there does not register (DEC-009).
- A later `postal cap` can change the same column.

**Not checked:** that the jail modules in `~/flakes` pass the variable to `postal-launch` without a change. It runs on the host, from the launcher's own environment, so they should.