# Installing postal on a host

These steps register each harness start with postal and blank `POSTAL_SOCKET` in every agent's shell (SL-004), and run the
broker as a user service (CHR-005, CHR-007). Do them in this order. Steps 1 and 2 are for the host. Step 3 is for each home: the
host's and each jail's. Step 4 checks the result. Step 5 is the broker.

The package, `postal-launcher`, exists for Linux only: `postal-launch` reads `/proc`. It holds:

```
bin/postal-launch            registers a launch; runs the Node it was built with, whatever PATH holds
bin/postal-run               starts a harness as a postal launch
share/postal/postal.zsh      the zsh functions claude, codex and pi
```

## 1. ~/flakes

Home Manager does not read `flake.overlays`. It applies the overlay list in `hosts.nix`'s `homeModule`.

| file | change |
|---|---|
| `flake.nix` | input `postal = { url = "github:davidlee/postal"; inputs.nixpkgs.follows = "nixpkgs"; };` |
| `overlays/postal.nix` | new, as below |
| `hosts.nix` | `homeModule`'s overlay list gains `(postalOverlay system)`, after `(agentsHostOverlay system)` |
| `features/terminal.nix` | the `utils` list gains `++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [postal-launcher]` |
| `bin/dev-checkouts` | `postal` joins the `inputs` list (and `bin/dev-checkouts-test` its expectations) |

`overlays/postal.nix`, in the shape of `overlays/agents-host.nix`:

```nix
{inputs}: system: _: _:
  inputs.nixpkgs.lib.optionalAttrs ((inputs.postal.packages.${system} or {}) ? postal-launcher) {
    inherit (inputs.postal.packages.${system}) postal-launcher;
  }
```

The guard tests for the package, not the system. Postal exports `dev-tools` for darwin too, so a test of the system alone would
pass on darwin and give an attribute that fails to evaluate.

The `features/terminal.nix` line gets the comment "registers harness starts with postal (postal-launch, postal-run)". Darwin hosts
that enable `utils` get nothing from it.

As a dev checkout, postal is built from `~/dev/postal`'s committed files by the read-only recipes (`just test` among them), and
`bin/upgrade` pushes it and re-locks it with the other checkouts. The lock itself names a pushed commit: lock it once with
`nix flake update postal`.

`hosts.nix`'s `factoryChecks` (`checks.factories`, run by `just test`) checks that a Linux home carries `postal-launcher`, that
Draupnir's does not, and that the `aarch64-darwin` overlay output has no `postal-launcher` attribute.

Rebuild: `just home-switch`. Then `command -v postal-launch postal-run` names the home profile (`~/.nix-profile/bin`).

A project's dev-env builds its jails from `~/flakes/agents`, so reload it (`direnv reload`) to get jails that register (DEC-014).
The launchers on PATH (`jcl`, `jcx`, `jpi`) exec an inner `jailed-<harness>` script; that inner script is the one that runs
`postal-launch`.

Check: a Linux home's `home.packages` holds `postal-launcher`, with both commands in its `bin/`. A darwin home still evaluates, and
its package set has no `postal-launcher` attribute.

## 2. ~/.config/zsh

In `functions.zsh`, remove the `claude` and `codex` functions (and their comments) that start through `hcom-run`. Keep `hcom()`.
Then source postal's file in their place:

```zsh
# claude, codex and pi start through postal-run (postal SL-004).
if (( $+commands[postal-run] )); then
  postal_zsh=${commands[postal-run]:A:h:h}/share/postal/postal.zsh
  [[ -r $postal_zsh ]] && source $postal_zsh
  unset postal_zsh
fi
```

The path comes from the installed command, so it does not depend on which profile holds the package. Without the package the shell
has no `claude`, `codex` or `pi` function, and each name runs the plain command.

## 3. Each home

Merge the fragments in `harness/` by hand into the seven files below. Jail homes are `~/.local/share/jail.nix/home/<name>`.
Back up each file first (`cp -p f f.pre-postal`); then `diff -u f.pre-postal f` should show only added lines.

| home | Claude `.claude/settings.json` | Codex `.codex/config.toml` | pi `.pi/agent/settings.json` |
|---|---|---|---|
| host (`~`) | merge the hook | add the table | add the pin |
| jail home `agent` | merge the hook | add the table | add the pin |
| jail home `agent-research` | — | — | add the pin; it has no `packages` list yet |

The shell and eca jails share `agent`, so they get this config too. That is harmless: they start no launch.

- **Claude**: merge `harness/claude/settings.json` into `settings.json`. It adds one `SessionStart` entry to `hooks`; keep any
  other hooks. With no `SessionStart` key yet, jq does it without reformatting the rest when the file is already in jq's layout
  (check `jq . f | diff - f` is empty first):

  ```sh
  jq --slurpfile fr harness/claude/settings.json '.hooks.SessionStart = $fr[0].hooks.SessionStart' f > f.new && cat f.new > f && rm f.new
  ```
- **Codex**: append `harness/codex/config.toml` (its `[shell_environment_policy]` table) to `config.toml`. Append in place
  (`cat >>`), so the file keeps its mode (0600). If Codex asks whether to
  trust the changed config, accept.
- **pi**: add `git:github.com/davidlee/postal@<commit>` to the `packages` list of `settings.json`, as zmux and pi-zmx are pinned.
  `<commit>` is the full SHA of a pushed commit of postal. `agent-research` has no `packages` list yet: the pin makes one. Do one
  home at a time, with no other pi running or starting in that home, and start pi there at once (step 4 runs on that start): the
  first start after the pin installs the package from GitHub, without its development dependencies, and prints a notice, not a
  warning. pi writes `settings.json` without a final newline; this keeps it so, and the diff shows only the pin:

  ```sh
  pin=git:github.com/davidlee/postal@<commit>
  printf '%s' "$(jq --arg p "$pin" '.packages += [$p]' f.pre-postal)" > f   # agent-research: '.packages = [$p]'
  ```

  Then `pi list` shows the pin (for a jail home, `HOME=<jail home> pi list`).

- **postal for jailed Claude and Codex** (jail home `agent` only; CHR-010): a jail sees only its own Nix closure, so the adapters
  that jailed Claude and Codex will run (SL-005) live in the home, at `~/.local/lib/postal`. `~/flakes` puts node 24 on the PATH of
  every jail that starts a postal launch. Unpack a pushed commit there with `npm pack`, not `npm install`: Node will not strip
  types from files under `node_modules`. On the host, from a scratch directory:

  ```sh
  commit=<full sha>   # the same commit as the pi pin
  dest=~/.local/share/jail.nix/home/agent/.local/lib/postal
  npm pack --silent "github:davidlee/postal#$commit"
  rm -rf "$dest" && mkdir -p "$dest" && tar -xzf postal-*.tgz -C "$dest" --strip-components=1
  echo "$commit" > "$dest/COMMIT"
  ```

  To bump it, repeat with the new commit. `COMMIT` records which commit is installed.

## 4. Check

Do these on the first start of each harness after step 3, with the broker running (step 5).

1. In each of the seven starts (zsh `claude`, `codex`, `pi`; `jcl`, `jcx`, `jpi`, `jailed-pi-research`), the agent's shell has
   `POSTAL_SOCKET` set and empty:

   ```sh
   [ "${POSTAL_SOCKET+set}" = set ] && [ -z "$POSTAL_SOCKET" ]
   ```

   - In the three unjailed starts, `ZMX_SESSION` is set too. Then `postal-run claude env` prints no `POSTAL_` variable, and the
     launch's registration file still holds the outer harness's `run`.
   - In the four jails nothing can register; the blank variable is what postal's tools will read.

   pi blanks the variable only if its postal extension loads. pi starts even when a pinned package fails to install, so check
   every pi home.
2. With the Codex fragment installed, Codex starts without config errors. Nothing checks Codex config automatically.
3. In `jcl` and `jcx`, the agent's shell runs postal's TypeScript from the home:

   ```sh
   node --input-type=module -e "import {LINE_LIMIT} from '$HOME/.local/lib/postal/client/lines.ts'; console.log(LINE_LIMIT)"
   ```

   It prints `1048576`.

The full list of checks by hand is in SL-004's `notes.md`, "Verification by hand", items 1-6. These are items 3 and 6.

## 5. The broker

The package `postal-broker` (Linux) is the broker, compiled at build time. `bin/postal-broker` starts it as `just run` does, and
reads the same variables (`docs/development.md`, "The broker as a program"). It writes no compiled files when it starts.

The feature `agents.postal` in `~/flakes` (`features/agents/postal.nix`) has both halves. `personal-linux` turns it on, and it
requires `services.postgresql`.

- **System:** a `postal` role with no superuser, createdb or createrole, and a `postal` database that it owns. An ident map lets
  the user's account connect as `postal` by peer, to that database only. Its line in `pg_hba.conf` comes before the module's
  `local all all peer`. Rebuild with `just system-switch`.
- **Home:** the user service `postal-broker`, on `$XDG_RUNTIME_DIR/postal`, as `postal`. It has no `RuntimeDirectory=`, because
  jails mount directories below it. It restarts after exit 1, every 5 s, which also covers a database that starts later: a user
  unit cannot be ordered after `postgresql.service`. `TimeoutStopSec=15` ends a stop that waits on a hanging database. Its output
  is its own journal stream, so the log never waits (RV-025 F-9). Rebuild with `just home-switch`.

The broker applies its migrations when it opens the database.

Check:

```sh
systemctl --user status postal-broker                     # active; the journal shows "the broker has started"
psql -U postal -d postal -tAc 'select rolsuper from pg_roles where rolname = current_user'   # f
psql -d "$USER" -tAc 'select 1'                           # the user's own role still connects
systemctl --user restart postal-broker                    # running agents keep messaging, without a restart of their own
```
