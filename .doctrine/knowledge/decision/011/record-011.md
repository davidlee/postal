# The broker runs one transaction at a time, on one database connection

Decided by the user, 2026-12-16, in the SL-003 design (inq-9).

- Each connection to a launch socket has a thread, which reads a whole request before it takes the lock.
- One lock guards the broker's state and its single database connection. No thread holds it while it reads or writes a socket. Replies are
  sent after the commit.
- Migrations are numbered SQL files, applied when the broker starts.
- If the database is down, the broker does not start. If the connection is lost, it exits, and its service manager restarts it. Adapters
  reconnect by themselves.
