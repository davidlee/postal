# CHR-010: Install postal for jailed Claude and Codex, with node on their PATH

SL-005 adds an MCP server for Claude and Codex, written in TypeScript and run by node. A jail sees only its own Nix closure
(`~/flakes/agents/jailed-agents.nix:400-402`), and `agents/` takes no postal input (`agents/postal-launch.nix:2-3`). So a server named in a
hand-installed home config (DEC-015) would not resolve inside `jcl` or `jcx`. This chore lays the plumbing ahead of SL-005: option d1
in `.doctrine/slice/005/research/research.md` X1, chosen by the user on 2026-12-19.

**Decided (user, 2026-12-19):**
- A separate npm install at a path postal owns, not pi's checkout. pi already installs postal into the jail home `agent`
  (`~/.pi/agent/git/github.com/davidlee/postal`), but pointing Claude and Codex there would couple their config to pi's layout and its
  update timing.
- Plumbing only now. SL-005 adds the MCP registration to `harness/` once the server exists.

**Change:**
1. `~/flakes`: node 24 on the PATH of every jail that starts a postal launch (Claude, Codex, pi), not only where pi runs. Condition:
   `piInJail || (hostIntegrations && postalHarness != null)`. A caller's own node still comes first. Tests:
   `agents/postal-launch-test.nix` (node with the launch, none in the shell or eca jails), and the existing node assertions in
   `agents/jailed-agents-test.nix`.
2. Jail home `agent` (`~/.local/share/jail.nix/home/agent`): a pushed commit unpacked at `~/.local/lib/postal` by `npm pack` and
   `tar`, with the commit in `COMMIT`. `agent-research` needs nothing: it serves pi only.
3. `docs/install.md`: the install step (§3) and its check (§4 item 3).

**Found while doing it (2026-12-19):** `npm install --prefix` puts the package under `node_modules`, and Node refuses to strip types
there (`ERR_UNSUPPORTED_NODE_MODULES_TYPE_STRIPPING`). `npm pack` fetches the same pinned commit, and unpacking it outside
`node_modules` works. Runtime dependencies, if they are ever added, would go in `~/.local/lib/postal/node_modules` via
`npm install --omit=dev` in that directory. pi does not hit this, because it loads extensions with its own loader. The package holds the
whole repository (3.7 MB). A `files` list in `package.json` could trim it, and would also trim the pi pin.

**Progress (2026-12-19):**
- [x] flakes: `postalLaunch` in `agents/jailed-agents.nix` gates both the launch and node. Red then green:
  `checks.postal-launch` (new node assertions), `checks.jailed-agents` (the Claude jail moved from "no node" to "node"). treefmt clean.
- [x] Installed at commit `1c992cd` (the host's Nix pin). The pi pins in the homes are at `d883e00`, so they need a bump (IMP-002).
  On the host, Node imports `client/lines.ts` from the install.
- [x] flakes `just test`, full suite: exit 0. postal `just gate`: green.
- [x] Landed (2026-12-19, nix-config 85d8dfe4, pushed). In the installed `jcl` and `jcx`, the inner jail sets `PATH` with
  `nodejs-24.22.3/bin`, along with `POSTAL_RUN`, `POSTAL_SOCKET` and `POSTAL_LAUNCH_DIR`, and mounts
  `jail.nix/home/agent` as `~`. Checked by reading the launcher scripts in the store.
- [x] The check in `docs/install.md` §4 item 3 prints `1048576` in `jcl` and `jcx` (user, 2026-12-19).

**Check:** inside `jcl` and `jcx`, `node` resolves, and it imports a module from the installed package (for example
`client/lines.ts`) by type stripping.

**Notes:**
- The client then exists in three copies: the host's Nix package, the pi pin and this install. Pin them to the same commit. IMP-002
  (one command to bump the pins) should cover this install too.
- With Codex's `required = true` (EVD-024), a missing install or a missing node stops Codex from starting, and SL-005's install doc
  must say so.

**Related:** SL-005, DEC-015, IMP-002, flakes DEC-123 (the in-jail quotient precedent, option a, not chosen).
