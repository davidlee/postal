# IDE-003: A broker config file for referees and other settings, instead of env vars

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

**Origin:** 2026-12-22, SL-008 design (inq-14). The human chose env vars for v1 (DEC-054) and asked for the config file to be backlogged.

## Idea

Register referees (and perhaps other broker settings) in one file, such as `~/.config/postal/referees.toml`, instead of `POSTAL_REFEREE_<NAME>` env vars.

- **Gains:** one place to list referees; per-referee timeout and extra arguments; possibly reload without a broker restart.
- **Costs:** a new format and parser, a file-location rule, reload or restart semantics. The broker has no config file today (`broker/main.lisp` `setting`).
- **Trigger to revisit:** a second or third referee, or a need for per-referee options that a wrapper script cannot carry.

**Related:** SL-008, DEC-047, DEC-054.
