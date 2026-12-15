# Rules that keep registration files from being misused

Decided by the user, 2026-12-16, in the SL-003 design (inq-11, which the user raised). It adds to DEC-006 (registration by file).

| Problem | Rule |
|---|---|
| An agent starts another harness from its shell. The launcher would overwrite the main session's registration. | The launcher registers only if `POSTAL_SOCKET` is unset. In an agent's shell it is set but blank (DEC-003). |
| A launch ID such as `../../x` could make the broker delete files elsewhere. | The broker accepts only well-formed IDs. It deletes only the known file and socket, then the empty directory, and never follows links. |
| A file names a launch that does not exist. | The broker ignores it unless the process that it names is running. (Until 2026-12-16: unless `zmx list` shows the session. Changed with DEC-006.) |
| Sandboxed Codex can write to `/tmp`. | There is no fallback to `/tmp`. Without `XDG_RUNTIME_DIR`, the launch has no messaging. |
| A file is broken or very large. | The broker limits the size, logs the file and skips it. It never stops for one. |

**Accepted limit.** An unjailed agent runs as the user, so it can get around these rules on purpose. It could, for example, register a jailed
launch as unjailed. Brief v0.1 section 3 already accepts that unjailed callers are not contained.

**Tested 2026-12-16.** A process in a plain `bwrap` jail, with its launch directory mounted read-only, cannot delete, replace, move or
chmod its socket, and does not see the registration files. Codex 0.177.3 in its own `workspace-write` sandbox can read a registration file but
not write one.
