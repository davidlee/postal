# ISS-004: A pre-spawned Claude Code session inherits another launch's postal identity

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Found during SL-007 design (2026-12-22, Claude Code with its background daemon, postal at 18ae3cc).

The human opened a Claude Code session in `~/dev/postal`. It ran as `orrery.54@1120460-1797745083`, a launch that the launcher had started in orrery for another Claude session (`claude -r`):

- Its environment carried that launch's `POSTAL_RUN` (`5cfa1b53…`), `ZMX_SESSION=orrery.54` and a blank `POSTAL_SOCKET`.
- Its parent process was `claude bg-spare --bg-spare …`, a session that Claude Code's daemon starts in advance, not a process under the launch's zmx shell.
- The launch's current conversation was the orrery session (`61a30122…`); the postal session's transcript was `b26032f0…`.

**Inference:** the daemon's spare sessions inherit the environment of the shell that started the daemon. When that shell is a postal launch, any session that later takes a spare speaks as that launch: its MCP adapter attaches with the launch's run.

**Effects seen:**

- Wakes go to the launch's current conversation only. A reviewer's mail for the postal session woke the orrery session, which answered that it was not the drafter and acknowledged mail it did not own. The postal session saw only what arrived after.
- When the human closed the orrery session, the broker retired the launch (23:59:00). The postal session lost its identity: its tools report `not-sent`, and replies to it strand.
- Both terminals showed `orrery.54`, so the human could not tell the sessions apart.

The launcher cannot see this: the harness that takes the spare is not one it started.

**Ideas, for the user to decide:** the adapter checks at attach that its process descends from the launch's process (the broker already reads `/proc`), and refuses or warns otherwise; the launcher stops Claude Code's daemon from inheriting its variables, if Claude offers a setting; or document that a postal launch must not be the shell that starts Claude Code's daemon.

Mail of the incident, readable in the database: messages `723c7b0f`, `3c8eb42d`, `92bfb4d7`, `5509ee72`, `5b41633e`, `ea02cf7c` (2026-12-21 23:54–23:57 UTC).
