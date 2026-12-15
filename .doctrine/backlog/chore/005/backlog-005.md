# CHR-005: Broker database role and peer mapping in the NixOS config

The broker must not connect as a superuser (RV-001 F-19, criterion 4). The user agreed on 2026-12-15 to a separate database
user, configured in `~/flakes`. Nothing needs it until the broker first uses the production database: development and tests use
a disposable cluster (CHR-004).

**Where:** the `postgresql` feature in `~/flakes/features/services.nix`. Today it creates one role, the user's own, which is a
superuser.

**Change:**
- A `postal` role with no superuser, createdb or createrole, and a `postal` database that it owns.
- A peer mapping that lets the user's account connect as `postal`, for that database only. The broker runs as a user service,
  and peer authentication otherwise allows only the role with the account's own name.

**Check:** the broker connects as `postal`, `rolsuper` is false, and the existing connections of the user's own role still work.

This limits damage from a broker bug. It does not stop other host processes of the same user, which already have superuser
access.
