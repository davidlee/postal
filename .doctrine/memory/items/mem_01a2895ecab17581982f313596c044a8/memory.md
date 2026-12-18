Used for SL-004 PHASE-08 VH checks (2026-12-19); same uid can read these for a bwrap jail's processes.

- Find the harness: `zmx list` gives the session pid (jailed: outer bwrap). Walk descendants for the
  harness comm (`.claude-wrapped`, `codex`, `pi`).
- Received env (before any extension blanks it): `tr '\0' '\n' < /proc/<pid>/environ | grep ^POSTAL_`.
- Jail filesystem: `ls -A /proc/<pid>/root/run/postal`.
- Mount options: `grep ' /run/postal ' /proc/<pid>/mountinfo` (look for `ro`).
- Socket: `socat -u /dev/null UNIX-CONNECT:/proc/<pid>/root/run/postal/postal.sock` (exit 0 = connected).

The agent's own shell is the wrong place to read "received": hooks/extensions blank POSTAL_SOCKET there.
Broker rows: dev DB `postal` — `DEV_DB_NAME=postal; eval "$(dev-db env)"; PGDATABASE=postal psql`, table `launches`.
