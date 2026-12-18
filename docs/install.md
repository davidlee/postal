# Installing postal on a host

These steps register each harness start with postal and blank `POSTAL_SOCKET` in every agent's shell (SL-004). Do them in this
order. Steps 1 and 2 are for the host. Step 3 is for each home: the host's and each jail's. Step 4 checks the result.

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

Rebuild: `just home-switch`. Until postal is pushed, add `--override-input postal path:/home/david/dev/postal` to every build. After
the push, lock the input with `nix flake update postal`.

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

| home | Claude `.claude/settings.json` | Codex `.codex/config.toml` | pi `.pi/agent/settings.json` |
|---|---|---|---|
| host (`~`) | merge the hook | add the table | add the pin |
| jail home `agent` | merge the hook | add the table | add the pin |
| jail home `agent-research` | — | — | add the pin; it has no `packages` list yet |

The shell and eca jails share `agent`, so they get this config too. That is harmless: they start no launch.

- **Claude**: merge `harness/claude/settings.json` into `settings.json`. It adds one `SessionStart` entry to `hooks`; keep any
  other hooks.
- **Codex**: append `harness/codex/config.toml` (its `[shell_environment_policy]` table) to `config.toml`. If Codex asks whether to
  trust the changed config, accept.
- **pi**: add `git:github.com/davidlee/postal@<commit>` to the `packages` list of `settings.json`, as zmux and pi-zmx are pinned.
  `<commit>` is a pushed commit of postal. pi installs the package without its development dependencies.

## 4. Check

Do these on the first start of each harness after step 3. Run the broker on the real runtime directory first:
`just run "$XDG_RUNTIME_DIR/postal"`.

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

The full list of checks by hand is in SL-004's `notes.md`, "Verification by hand", items 1-6. These are items 3 and 6.
