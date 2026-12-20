The Claude and Codex MCP entries in harness/ run node on an absolute path under ~/.local/lib/postal, installed in the agent jail home by npm pack and tar (CHR-010). No runtime dependencies. The installed copy is pinned with the pi pin and the host package. The CLI is not installed in jails: it refuses to run while POSTAL_SOCKET is set (DEC-003) and the human socket never enters a jail (ADR-001). Extends DEC-015. User decision, 2026-12-19.



**Correction (2026-12-21, SL-005 audit RV-032 F-5):** postal's files are also installed in the host's home (`~/.local/lib/postal`), so unjailed Claude and Codex run the MCP server and the hook from the same absolute path as jailed ones. The install guide (`docs/install.md`) covers the host home, the `agent` jail home and the pi pins in each home. Claude gets the path as `${HOME}/…` and Codex through `sh -c`, because neither expands `~` in MCP args (EVD-038). User approval of the install, 2026-12-20.
