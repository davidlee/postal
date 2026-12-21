# CHR-009: Back up the broker's database with the host's PostgreSQL backups

The broker's database, `postal` on the host's cluster (CHR-005), has no backup. Today it holds only launches, which the broker
rebuilds from the registration files when it starts. From step 4 of the build order it holds mail, which nothing else holds. So a backup
is needed before step 4 is in daily use.

**What exists.** `~/flakes` has one PostgreSQL backup: the feature `satan.postgres-backup`, with its script in
`features/satan/postgres-backup` (flakes SL-017). It does not cover the host's cluster. It dumps the `satan` database inside the
Oubliette assistant room, through an SSH tunnel to the room's socket. Each day at 03:00 it writes a set (`full.dump` and
`schema.dump`, custom format, `pg_dump` from PostgreSQL 18) to a private directory under `~/.local/state/oubliette/backups/`. It publishes
a set only when both dumps succeed, and keeps the newest 30. No host database (the user's own, `corpus`, `satan_memory`, `postal`)
has a backup.

**Observed 2026-12-19:** that backup has failed on most days for two weeks (13 `Failed to start` in 14 days of its journal). The room's
SSH socket `/run/capsule-room/assistant/ssh.sock` was missing. That is a `~/flakes` matter, but it bears on reuse: copying its tunnel
code would copy its failure.

**Change:**
- Split the script into the part that does not depend on the source (a private set directory, both dumps, rename on success, keep
  30) and the connection (room tunnel or local socket). Do not make a second copy.
- Back up `postal` from the host's socket, as the role `postal`, which owns its database: it needs no superuser. Its peer map
  (`agents.postal`, `features/agents/postal.nix`) already allows that, for that database only.
- Its own user service and timer, or one more target of a shared one. Decide in the sketch. Put the destination beside the others,
  under `~/.local/state/`.

**Check:** a run writes a set with both dumps. `pg_restore --list` reads them. A restore into a scratch database gives the same tables
and row counts. A failure publishes nothing and fails the unit.

**Related:** CHR-005 (the role), CHR-007 (the service), `agents.postal` in `~/flakes`.

**Done 2026-12-22.** In `~/flakes`: the shared script is `features/services/pg-dump-set`, which takes a destination and libpq's variables.
`satan-postgres-backup` keeps only the room's tunnel and calls it. `agents.postal` has its own service and timer, `postal-backup`, so that a failure of
the room does not touch it. The sets are in `~/.local/state/postal-backup/`. A failed run is tried 5 times, 30 s apart, because a run caught up at login can
come before PostgreSQL is up. How to back up and restore: `docs/install.md`, "Backups".

Verified: the installed service wrote a set as `postal` with the broker running. Restored into a disposable cluster with the commands of
`docs/install.md`, all 10 tables have the same rows and contents as the live database, and the schemas are equal (compare with the same `TimeZone`). With a
missing database the unit fails, stops after 5 tries and publishes nothing. `checks.<system>.pg-dump-set` in `~/flakes` covers publication, restore,
failure and retention.

**Not verified:** a room backup that succeeds. The room is not up, which is also why that backup has failed since 2026-11-09. With the room down it still
fails as before and leaves nothing behind.
