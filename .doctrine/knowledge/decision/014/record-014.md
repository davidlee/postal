Decided by the user, 2026-12-18, in the SL-004 design (inq-4).

- A module in ~/flakes/agents (postal-launch.nix) adds an add-runtime snippet that runs `postal-launch <harness> --jail-path /run/postal`, found on the launching PATH, and on success binds POSTAL_LAUNCH_DIR read-only at /run/postal and sets POSTAL_SOCKET and POSTAL_RUN with --setenv.
- Applied under hostIntegrations, for the Claude, Codex and pi jails (jailed-pi-research is pi). A per-jail option turns it off. Declared jails never get it (flakes DEC-131, REQ-031).
- postal-launch missing: one warning line on stderr, and the jail starts without messaging, unless the option turned it off. postal-launch failing: its own `postal: no messaging` line, and the jail starts.
- Tests: agents/postal-launch-test.nix with the fake bwrap: success, failure, missing, turned off.
- flakes SPEC-003 gets a postal row and its degrade cases, by revision.