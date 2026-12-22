# IMP-006: Report each session's context size to the broker, and weigh a context threshold at rally open

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

**Origin:** 2026-12-22, SL-008 design (inq-23). The human chose no threshold for v1 (DEC-060) and asked for this as an IMP.

## Improvement

Let the broker know how large each session's context is, so it can refuse or warn at rally open (and perhaps hold wakes) for a session whose wake would re-send a large uncached context (RSK-004).

- Each harness needs its own measure: transcript size from the hook's `transcript_path` (Claude, Codex), or pi's token count. A spike per harness is needed.
- A report field at turn start (`report-turn`), stored on the launch.
- A threshold at open, with a value from data, not guesswork. Codex's and pi's cache windows are still unknown.

**Related:** RSK-004, SL-008, DEC-060, IDE-001.
