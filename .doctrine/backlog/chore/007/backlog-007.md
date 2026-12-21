# CHR-007: Run the broker as a user service

The brief makes the broker a user service on the host. SL-003 (launches and attachments) built the program, and left the service for later
(its design, section 6). Daily use from step 4 of the build order needs it. Today only `just run` starts a broker, by hand. Where the unit is
defined is still to be decided: `~/flakes` is the likely place, beside the database role (CHR-005).

How the program starts, stops and logs is in `docs/development.md`.

**What the unit must get right:**

- **No `RuntimeDirectory=` for the runtime path.** Jails have its directories mounted, and systemd would delete them when the broker stops
  (SL-003 design, section 2).
- **Restart after exit 1.** The broker ends itself when it loses the database or a check fails, and relies on being started again (DEC-011). Exit
  0 is a stop that somebody asked for.
- **A stop timeout.** On SIGTERM the broker finishes the change in progress, and waits for a hanging database without a limit (RV-025 F-5).
  The service manager has to end it then.
- **The log's output.** The broker looks whether standard error can be written, and then makes a blocking write. Another process that fills
  the same pipe in between can block it, also while it holds the state lock (RV-025 F-9). Either give it an output that no other process writes
  to, or reopen `/proc/self/fd/2` with `O_NONBLOCK` in `write-log` (`broker/main.lisp`). Check that the second works on the journal's output:
  a socket cannot be reopened that way.

**Check:** agents that were running before a restart of the service have messaging after it, without a restart of their own.

**Deployed 2026-12-19.** Package `postal-broker` (postal 940c41a); unit in `agents.postal` (`~/flakes` e8c1b4a3); `docs/install.md` step 5.
The log's output is the unit's own journal stream, so `write-log` is unchanged. Verified: it starts on the host and registers the
existing launches from their files; `systemctl --user restart` stops it with exit 0 and its launches remain; after SIGKILL it starts
again in 5 s (`NRestarts=1`). **Open:** "agents have messaging after a restart" cannot be checked until step 4 gives them mail. Check
it then, and close this.

**Closed 2026-12-21, resolved done.** The last check passed in SL-005 PHASE-11 (check 12): the broker stopped 08:05:17 and started
08:05:25; an agent that was running sent while it was down, got one result, and the pending message was kept (messages and deliveries
1 to 2). The tool-call-across-a-broker-restart case is also automated in the cross-process test.
