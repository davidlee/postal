# IMP-002: One command to bump pi git pins across harness homes

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

## Context

SL-004 inq-9 (2026-12-18): postal's pi extension reaches pi by a git pin, `git:github.com/davidlee/postal@<commit>`, in each pi
`settings.json`. Three homes carry pi pins today: host `~/.pi/agent/settings.json`, and the jail homes `agent` and `agent-research`
under `~/.local/share/jail.nix/home/`. zmux and pi-zmx are pinned the same way, and each bump is a hand edit in every home.
The user finds this painful.

## Want

One shared command (a just module, or similar) that bumps a named pin to a commit, or to a repo's current `HEAD`, in every pi home at
once. It covers postal, zmux and pi-zmx. Where it lives (postal, zmux or `~/flakes`) is open: it serves all three, so `~/flakes` may
be the better home.
