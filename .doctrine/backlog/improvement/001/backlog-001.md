# Real launchers register launches with postal

The launchers in `~/flakes/agents` must register each launch by writing a file, set `POSTAL_SOCKET` and `POSTAL_RUN`, and mount the
launch's socket directory in its jail. Today they do none of this. They do not retire launches: the broker does (DEC-006).

SL-003 (launches and attachments) decides how, and tests it with stub harnesses. Step 4 of the v0.1 build order (mailbox, CLI and agent
tools) needs this first, because it runs in the real harnesses. The brief's build order did not name it. The user made it separate work
on 2026-12-16.

**What each launcher must do** is in the SL-003 design, section 2 (`.doctrine/slice/003/design.md`), with the registration file's format. It
rests on DEC-006 (register by file) and DEC-009 (rules against misuse).

Codex gives its MCP server only the variables that its config names (`env_vars` in `spikes/codex/mkhome.sh`), so the config must name
`POSTAL_RUN` as well as `POSTAL_SOCKET`.

**The model** is `tests/launcher.ts` (SL-003, PHASE-10). What to watch for in a real launcher is in the notes of SL-003, "PHASE-10", under "For the real launchers".

**Also to build and try with each real harness:** the agent's shell blanks `POSTAL_SOCKET` even when its own harness had no socket (DEC-003, extended on 2026-12-16).

**Promoted to SL-004** on 2026-12-18. zmux is not changed (zmux DEC-022): unjailed launches register through `zmx-new`'s runner, set in the zsh functions.
