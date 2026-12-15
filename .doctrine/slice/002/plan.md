# Plan SL-002: order of the tasks

The design (`design.md`) says what each task must do. This file only orders them. Each task ends with a commit that names its files.

1. **Wire and broker** (design section 3): line format, `stayConnected`, restart, current conversation, `#conn`, notices. Tests first.
2. **Hook and MCP server** (section 3): `isMain`, turn ID, notice, blank variable, `postal_probe`. Tests first.
3. **Harness fixtures and scripts** (sections 2 and 3): Claude, Codex and pi stubs, `trial.sh`, `drive.sh`, `isolate.sh`, README.
   `node --test spikes/` passes before any trial.
4. **First checks** (section 4), with the temporary `flake.nix` edit, which is never committed. No login needed.
   Stop and ask the user if a jailed session cannot be driven through zmx.
5. **The user logs in** to the scratch Claude and Codex homes.
6. **Socket isolation** (section 4). It uses no model.
7. **pi trials**, then evidence records.
8. **Claude trials**, then evidence records.
9. **Codex trials**, then evidence records. The quick switch back comes last.
10. **Table**: `docs/harness-capabilities.md`, then one list of unsupported cells for the user's ruling.
11. **After the ruling** (section 5): the brief, and the evidence for DEC-002, DEC-003 and DEC-004.
12. **Cleanup** (section 6): revert `flake.nix`, the user logs out, empty folders removed.

A result that looks release-blocking stops the trials and goes to the user at once.
