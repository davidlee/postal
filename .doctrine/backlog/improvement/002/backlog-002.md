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

## Done (2026-12-19) — nix-config 2d80c9b1 (not pushed)

`~/flakes` won: it serves postal, zmux and pi-zmx, and `bin/dev-checkouts path` already locates their checkouts.

- `bin/pi-pin <repo> [<rev>]` (`just pi-pin repo rev=`), modelled on `bin/room-bump`.
  - `<rev>` defaults to the checkout's `HEAD`, resolved to a full sha. It is refused unless it is on the checkout's upstream,
    because pi fetches the package from GitHub. With no checkout, a full sha is accepted, unchecked, with a warning.
  - Homes: `$HOME` and each `~/.local/share/jail.nix/home/*` (override: `JAIL_NIX_HOMES`), so a new jail home joins by itself.
  - In each home that pins `git:github.com/davidlee/<repo>@<sha>`, it rewrites the sha in `settings.json` (sed: the file keeps
    its formatting), then runs `PI_CODING_AGENT_DIR=<home>/.pi/agent pi update <source>` from the host. Some jail profiles have
    no network, so they cannot fetch the package themselves. If that fails, the pin still moves, and pi reconciles it at its
    next start (pi docs `packages.md`).
  - A home with a pack install (`.local/lib/<repo>/COMMIT`, CHR-010) is re-packed at the same commit.
- `bin/pi-pin-test`: 32 behaviour checks, with fake `pi` and `npm` and local bare upstreams. Added to `just test`. shellcheck
  and shfmt clean; treefmt check green.
- Live run: `bin/pi-pin postal 1c992cd` moved the host, `agent` and `agent-research` pins from `d883e00`; all three clones
  are at `1c992cd`. The pack install was already at `1c992cd`. No change to `harness/`, `client/` or `package.json` between
  the two commits.

Not covered: the host's Nix pin (`nix flake update postal`), which `just update-local` already re-locks.

Full `~/flakes` `just test` stops in `checks.llm-gateway`, unrelated to this change: the "lock" commit c669c83a brought in a
litellm without `_is_off_peak`, which `features/agents/gateway/gateway-test` `price_now` imports.

Update (2026-12-20): the user fixed `gateway-test` in c66aaa92. With that, the full `just test` passes, and system and home
are switched.
