# ISS-001: A session-start hook that runs before the broker has opened the launch's socket reports nothing

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Found in SL-006 PHASE-15 (2026-12-22, Claude Code 2.1.353, postal db028ca).

A launch is registered by a file, and the broker opens its socket at its next check, up to 1 s later (`POSTAL_CHECK_INTERVAL_MS`). An unjailed Claude runs its `SessionStart` hook about
0.1 to 0.2 s after the file is written. The hook tries to connect once and exits 0. In four of four unjailed starts that were checked, the broker had no conversation for the launch. A jailed Claude
starts more slowly, and its report arrived. That the missing socket is the cause is inferred from the times, not seen in the hook.

**Effect:** small. The hook of the first prompt reports the conversation, and a wake of Claude does not need it. Until then the launch has no conversation.

**Ideas:** the hook tries again until its limit of 1 s; or `postal-launch` waits for the socket; or the broker watches the directory instead of looking once a second. The adapters already reconnect.
