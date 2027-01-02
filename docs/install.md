# Installing postal on a host

After these steps, the broker runs as a user service, each start of Claude, Codex or pi is registered with it, and the agents in
them have postal's tools. The agent's own shell sees an empty `POSTAL_SOCKET`.

Each letter-and-number code in this guide names a record in `.doctrine/`, which `doctrine show CODE` prints: `DEC` is a decision, `EVD` an
observation, `CHR` and `IMP` a piece of work, `SL` a change, `RV` a review with findings `F-1` and so on.

- **On a new host**, do step 1, start the broker (step 5), and then do steps 2, 3 and 4.
- **To bring an installed postal to a new commit**, follow step 6. The broker always goes first.
- **To go back**, follow step 7.

The package, `postal-launcher`, exists for Linux only: `postal-launch` reads `/proc`. It holds:

```
bin/postal-launch            registers a launch; runs the Node it was built with, whatever PATH holds
bin/postal-run               starts a harness as a postal launch
bin/postal                   runs lib/postal/cli/postal.ts on the store's Node 24
share/postal/postal.zsh      the zsh functions claude, codex and pi
share/zsh/site-functions/_postal   the zsh completion for postal
```

`postal` is for the host. `~/flakes` wires only `postal-launch` into jails, so no jail gets it.

## Recover a Codex thread without messaging

Exit Codex and run `codex resume <thread-id>` from the project directory in a fresh zsh terminal.
The shell function starts a new Postal launch for the existing thread. Registration failures
leave the reason visible for three seconds before the harness starts. Nested starts stay quiet.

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

Rebuild: `just home-switch`. Then `command -v postal-launch postal-run postal` names the home profile (`~/.nix-profile/bin`).

A project's dev-env builds its jails from `~/flakes/agents`, so reload it (`direnv reload`) to get jails that register (DEC-014).
The launchers on PATH (`jcl`, `jcx`, `jpi`) exec an inner `jailed-<harness>` script; that inner script is the one that runs
`postal-launch`.

Check: a Linux home's `home.packages` holds `postal-launcher`, with all three commands in its `bin/` and `share/zsh/site-functions/_postal`.
A darwin home still evaluates, and its package set has no `postal-launcher` attribute.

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

The package also installs the completion `_postal` in `share/zsh/site-functions/`. After `just home-switch`, check that `postal <TAB>`
completes its commands. Whether zsh finds `site-functions` from the home profile, or `fpath` needs a line, is checked at install; if
completion does not work, add the home profile's `share/zsh/site-functions` to `fpath` before `compinit`.

## 3. Each home

A harness reads its settings from its home: the host's, `~`, or that of its jail, below `~/.local/share/jail.nix/home/`.

| home | postal in `.local/lib/postal` | Claude | Codex | pi |
|---|---|---|---|---|
| host, `~` | install | merge | merge | add the pin |
| jail home `agent` | install | merge | merge | add the pin |
| jail home `agent-research` | — | — | — | add the pin |

Treat any other jail home in which Claude, Codex or pi runs in the same way. The shell and eca jails share `agent`, so they get this configuration too. That is harmless: they start no launch.

Do them in the order below: postal's files first. **Codex does not start** when its configuration names postal's server and the server cannot
start (EVD-024), for example because `~/.local/lib/postal` or `node` is missing. A broker that is down is no such problem: the
server starts without one.

Run the commands in a checkout of postal at the commit to install. Set these first; the commit must be pushed, because npm and pi
fetch it from GitHub:

```sh
commit=$(git rev-parse HEAD)
jail=~/.local/share/jail.nix/home/agent
old=pre-postal-$(git rev-parse --short HEAD)
```

Each command below can be run again: what is there already is not added a second time. Before the first change, each file is copied to
one that ends in `.$old`; a second run leaves that copy alone.

### postal's files

Claude and Codex run two programs from `~/.local/lib/postal`: the MCP server `mcp/postal-mcp.ts`, which has the agent's tools, and the
hook `hook/postal-hook.ts`, which tells the broker the current conversation and turn. Both import from `client/`, so the install is the whole
package. The MCP server, and in pi the extension, is the harness's *adapter*: it keeps the connection to the broker. It has no `dependencies`, so nothing else is installed with it.

```sh
for home in ~ "$jail"; do
  (
    set -e
    scratch=$(mktemp -d) dest=$home/.local/lib/postal
    cd "$scratch"
    npm pack --silent "github:davidlee/postal#$commit"
    rm -rf "$dest.new"
    mkdir -p "$dest.new"
    tar -xzf postal-*.tgz -C "$dest.new" --strip-components=1
    echo "$commit" > "$dest.new/COMMIT"
    rm -rf "$dest"
    mv "$dest.new" "$dest"
    rm -rf "$scratch"
  )
done
```

Use `npm pack` and not `npm install`: Node does not strip types from files below `node_modules`. `COMMIT` records what is installed,
and `just pi-pin` (step 6) updates only a home that has it.

Both programs need Node 24 or later, as `node`. Each jail has it on its `PATH` (CHR-010). On the host, Claude takes `node` from its own
`PATH`, and Codex runs its hooks in a login shell, so check both:

```sh
node --version
"$SHELL" -lc 'node --version'
```

### Claude

There are two files. `.claude/settings.json` gets the hooks, and `.claude.json`, beside the directory `.claude`, gets the MCP server: Claude reads
no server from `settings.json` (EVD-037).

The first command adds each entry of `harness/claude/settings.json` that is not there yet, and keeps all other hooks. It writes the file in
jq's layout, so `jq . "$f" | diff - "$f"` should be empty before it. Otherwise the diff at the end also shows changes of layout.

```sh
for home in ~ "$jail"; do
  f=$home/.claude/settings.json
  mkdir -p "$home/.claude"
  [ -e "$f" ] || echo '{}' > "$f"
  cp -np "$f" "$f.$old"
  jq --slurpfile new harness/claude/settings.json 'reduce ($new[0].hooks | to_entries[]) as $e (.;
    .hooks[$e.key] |= (. // []) + ($e.value - (. // [])))' "$f" > "$f.new" &&
    cat "$f.new" > "$f"
  rm "$f.new"
  diff -u "$f.$old" "$f"
done
```

The diff adds one `SessionStart` entry with `CLAUDE_ENV_FILE` (unless it was there), and one each of `SessionStart`, `UserPromptSubmit`,
`Stop` and `Interrupt` with `postal-hook.ts`. `Stop` has a timeout of 5 s and `Interrupt` of 2 s: `Stop` is the guard that refuses to end the
turn of a holder in a rally, and `Interrupt` reports that the user interrupted the turn. It removes nothing except that a line before an added entry may gain a comma.

Let Claude itself add the server, because a running Claude also writes to `.claude.json`. `command` avoids the zsh function of step 2:

```sh
for home in ~ "$jail"; do
  HOME=$home command claude mcp add-json --scope user postal "$(jq -c .mcpServers.postal harness/claude/claude.json)"
done
```

When the server is already there, this says so and changes nothing.

### Codex

There are two files. `.codex/config.toml` gets the table that blanks the variable and the MCP server, and `.codex/hooks.json` gets the hooks:
with hooks in both files Codex warns at each start (RV-032 F-8), and the hooks of your own are already in `hooks.json`.

Append the two parts of `harness/codex/config.toml` to `.codex/config.toml`: first the table that blanks the variable, then the server. Each part
is skipped when its table is there. Appending keeps the file's mode, and the approvals of the hooks before it.

```sh
for home in ~ "$jail"; do
  f=$home/.codex/config.toml new=harness/codex/config.toml
  mkdir -p "$home/.codex"
  [ -e "$f" ] || : > "$f"
  cp -np "$f" "$f.$old"
  grep -q '^\[shell_environment_policy\]' "$f" || { echo; sed '/^$/,$d' "$new"; } >> "$f"
  grep -q '^\[mcp_servers\.postal\]' "$f" || sed -n '/^$/,$p' "$new" >> "$f"
  diff -u "$f.$old" "$f"
done
```

The diff has only added lines. If the file already had a `[shell_environment_policy]` table of your own, its `set` needs
`POSTAL_SOCKET = ""`. An entry for postal's server that was there already is not changed: if its `env_vars` has no `CODEX_HOME`, add it by hand (step 6, "To wakes").

Merge `harness/codex/hooks.json` into `.codex/hooks.json` with the command of Claude's hooks. It creates the file when there is none, adds each
entry that is not there yet, and keeps your own hooks; a second run adds nothing.

```sh
for home in ~ "$jail"; do
  f=$home/.codex/hooks.json
  [ -e "$f" ] || echo '{}' > "$f"
  cp -np "$f" "$f.$old"
  jq --slurpfile new harness/codex/hooks.json 'reduce ($new[0].hooks | to_entries[]) as $e (.;
    .hooks[$e.key] |= (. // []) + ($e.value - (. // [])))' "$f" > "$f.new" &&
    cat "$f.new" > "$f"
  rm "$f.new"
  diff -u "$f.$old" "$f"
done
```

The diff adds one each of `SessionStart`, `UserPromptSubmit`, `Stop` and `Interrupt` with `postal-hook.ts`, with the same timeouts as Claude's.

**From an install of 094478f or earlier**, postal's hooks are also at the end of `.codex/config.toml`: the comment "postal: report the
conversation", then `[[hooks.SessionStart]]`, `[[hooks.SessionStart.hooks]]`, `type` and `command`, and the same four lines for
`UserPromptSubmit`. Take them out, or Codex runs each hook twice:

```sh
for home in ~ "$jail"; do
  f=$home/.codex/config.toml
  awk '/^# postal: report the conversation/ { skip = 1 }
    skip && /^command = "node ~\/\.local\/lib\/postal\/hook\/postal-hook\.ts"$/ { if (++n == 2) skip = 0; next }
    !skip' "$f" > "$f.new" && cat "$f.new" > "$f"
  rm "$f.new"
  diff -u "$f.$old" "$f"
done
```

The diff removes those ten lines and nothing else. Their approvals, the tables `[hooks.state."<home>/.codex/config.toml:session_start:0:0"]`
and `[hooks.state."<home>/.codex/config.toml:user_prompt_submit:0:0"]`, are then unused; you may delete them by hand.

**Approve the hooks.** Codex runs a hook only when its user has approved it, and `codex exec` does not mention one that it skips (EVD-039). So
start Codex once in each home: `codex` on the host and `jcx` in a project with jails. It shows "Hooks need review". Choose "Review
hooks", check that every command is `node ~/.local/lib/postal/hook/postal-hook.ts`, and trust them. Do this again whenever a hook's command or
the configuration file that declares it changes: hooks moved from `config.toml` to `hooks.json` need approval again. An update of postal's files does not need it.

If Codex warns that it loads hooks from both `hooks.json` and `config.toml`, a hook table is left in `config.toml`: take it out as above.

### pi

pi needs its pin only: the package holds postal's extension, which has the tools, wakes the session, and reports its conversation and turns. Add
`git:github.com/davidlee/postal@<commit>` to the `packages` list of `.pi/agent/settings.json`. Do one home at a time, with no
other pi running or starting in it, and start pi there at once: that start fetches the package.

```sh
f=~/.pi/agent/settings.json
[ -e "$f" ] || { mkdir -p "${f%/*}" && echo '{}' > "$f"; }
cp -np "$f" "$f.$old"
pins=$(jq --arg pin "git:github.com/davidlee/postal@$commit" \
  'if any(.packages[]?; tostring | contains("davidlee/postal@")) then . else .packages += [$pin] end' "$f") &&
  printf '%s' "$pins" > "$f"
diff -u "$f.$old" "$f"
```

The other two files are `$jail/.pi/agent/settings.json` and the same file in `agent-research`.

The diff shows only the pin, if the file was in jq's layout: pi writes this file without a final newline, and so does the command. A pin that is there already stays at its commit: step 6 moves it. Then
`pi list` shows the pin (for a jail home, `HOME=<jail home> pi list`).

## 4. Check

Do these on the first start of each harness after step 3, with the broker running (step 5).

1. In each of the seven starts (zsh `claude`, `codex`, `pi`; `jcl`, `jcx`, `jpi`, `zmx-new jailed-pi-research`), the agent's shell has
   `POSTAL_SOCKET` set and empty. Start `jailed-pi-research` through `zmx-new`, as `jcl`, `jcx` and `jpi` do for theirs: postal
   registers a launch only inside a zmx session (`launcher/postal-launch.ts` reads `ZMX_SESSION`), and started bare it has no mailbox
   (RV-032 F-9).

   ```sh
   [ "${POSTAL_SOCKET+set}" = set ] && [ -z "$POSTAL_SOCKET" ]
   ```

   - In the three unjailed starts, `ZMX_SESSION` is set too. Then `postal-run claude env` prints no `POSTAL_` variable, and the
     launch's registration file still holds the outer harness's `run`.
   - In the four jails nothing can register; a harness started from the agent's shell finds the blank variable, and so no messaging.

   In the same shell, from an unjailed start on the host, `postal` refuses: it prints
   `postal: refusing to run inside an agent session (POSTAL_SOCKET is set)` on standard error and exits with 2.

   pi blanks the variable only if its postal extension loads. pi starts even when a pinned package fails to install, so check
   every pi home.
2. In Claude and in Codex, on the host and in the jail, `/mcp` lists the server `postal` as connected, with 10 tools.
3. In each of the seven starts, tell the agent: "Call postal_self_identify with the role test." The result must say `"applied":true`. That
   shows the tools, the broker and the report of the conversation together. `false` means that the broker does not know this conversation as the launch's
   current one, so the hook, or in pi the extension, did not run or failed:

   | harness | look at |
   |---|---|
   | Codex | `/hooks` shows whether all the hooks are approved. "hook exited with code 127" means that a login shell finds no `node`; 1, that postal's files are missing. |
   | Claude | `/hooks` lists all the hooks. `claude --debug` shows how each run ended. |
   | all | The broker's log has a line `conversation-changed` for each new conversation: `journalctl --user -u postal-broker`. |

4. Check a wake, as in step 5, "Wakes and the send cap".
5. On the host, in your own shell, `postal list` shows the agents and `postal <TAB>` completes the commands. In a jail,
   `command -v postal` prints nothing.

The other checks by hand are in SL-004's `notes.md`, "Verification by hand".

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

The broker applies its migrations when it opens the database. The second one adds the mailbox. From then on the database holds mail that exists
nowhere else; "Backups" below is about its copies. The third adds wakes and the send cap. It keeps all mail, and mail from before it wakes nobody. The fourth adds an index only. The fifth adds the human address, and the sixth the rallies (step 6, "To rallies").

Check:

```sh
systemctl --user status postal-broker                     # active; the journal shows "the broker has started"
psql -U postal -d postal -tAc 'select rolsuper from pg_roles where rolname = current_user'   # f
psql -d "$USER" -tAc 'select 1'                           # the user's own role still connects
systemctl --user restart postal-broker                    # running agents keep messaging, without a restart of their own
```

### Notifications

When mail reaches `human` (an agent's message or reply, or a stranded notice), the broker runs a desktop notification.
`POSTAL_NOTIFY` chooses the program:

| `POSTAL_NOTIFY` | Effect |
|---|---|
| unset | `/run/current-system/sw/bin/notify-send` |
| an absolute path | that program |
| set and blank, or only whitespace | notifications off; the broker logs that once at start |
| anything else, a relative path for example | the broker refuses to start |

The broker runs `<program> -u critical -a postal -- <title> <body>`, with no shell, one at a time. A letter's title is
`postal: <name> (<project>)` and its body is `d:<8> <preview>`; a stranded notice's title is `postal: <name> retired (<project>)`
and its body is `d:<8> your message m:<8> was not acknowledged`. The program is killed after 5 s. A program that cannot start,
ends non-zero or is killed is logged, and the mail stays. Notifications are not replayed for mail that was there before the broker
started. Set `POSTAL_NOTIFY` in the broker's environment before it starts; `journalctl --user -u postal-broker` shows the log line
for a blank setting or a failure.

### Referees

A rally can have a *referee*: a program that the broker runs to learn whose turn it is, and whether the exchange is over. The human
registers each one by name; an agent chooses it by that name when it opens a rally. The broker has none until one is set.

- **Registering.** Set `POSTAL_REFEREE_<NAME>` to the absolute path of the program, in the broker's environment before it starts, as for
  `POSTAL_NOTIFY`, through `~/flakes`. `<NAME>` is `[A-Z0-9][A-Z0-9_]*`. It registers the name in lower case with `-` for `_`, so
  `POSTAL_REFEREE_DOCTRINE_RV` is the referee `doctrine-rv`. A blank value registers nothing. A value that is not an absolute path, or
  a `<NAME>` outside that form, stops the broker, and the message names the variable. The broker logs the registered names at start:
  `journalctl --user -u postal-broker | grep referees`.
- **The doctrine referee** is the flake output `postal-referee-doctrine-rv`. It reads a doctrine review ledger (RV): the rally ends when
  nothing in the review is outstanding. Set `POSTAL_REFEREE_DOCTRINE_RV=/…/bin/postal-referee-doctrine-rv`, the output's path.
- **`doctrine` must be on the broker's `PATH`.** The doctrine referee runs `doctrine show --json`, and finds `doctrine` on the `PATH`
  that it gets from the broker. `doctrine show` starts no child process.
- **A referee only reads (DEC-062).** The broker runs it with the reference as its only argument, in the opener's worktree, with the
  broker's own environment, and ends it after 10 s. It must run nothing that it finds in the worktree. Register nothing that writes.
- **Check it** against the installed doctrine, from the worktree of a ledger, before registering it, and again after each upgrade of
  doctrine: `just check-doctrine-contract` (`docs/development.md`, "Checks outside the gate").

A referee that fails holds the turn where it is, and three failures in a row end the rally as faulted. `postal rally show` names the fault.

### Backups

`agents.postal` also has the user service `postal-backup` and its timer. Each day at 03:00, or at the next login if the computer was off, it writes a set
to `~/.local/state/postal-backup/<UTC time>-<pid>/`: `full.dump`, and `schema.dump` without rows. A set appears only when both dumps succeeded, and the newest 30 are kept.
Other files in that directory are left alone. A run that fails is tried 5 times in all; then the unit stays failed, which `sleipnir-doctor` shows.

A backup can be a day old, so make one by hand before anything risky. The broker can keep running:

```sh
systemctl --user start postal-backup                      # waits; no output means that it succeeded
journalctl --user -u postal-backup -n 3                   # names the new set
systemctl --user list-timers postal-backup
```

The sets are on the same disk as the database, so they do not help when the disk is lost.

**Restore.** This replaces the whole database: mail from after the backup is lost. The set's migrations must not be newer than the broker's (step 7).

```sh
set=~/.local/state/postal-backup/<set>
pg_restore --list "$set/full.dump" > /dev/null &&         # the dump can be read
  systemctl --user stop postal-broker &&
  psql -d postgres -v ON_ERROR_STOP=1 -c 'alter database postal rename to postal_old' -c 'create database postal owner postal' &&
  pg_restore -U postal -d postal --exit-on-error --single-transaction "$set/full.dump" &&
  systemctl --user start postal-broker
```

The old database stays as `postal_old`. Once the mail is there, remove it: `psql -d postgres -c 'drop database postal_old'`.

### Wakes and the send cap

The broker wakes an idle agent when mail arrives, and refuses the sends of a turn above a cap.

- **A wake** starts a turn in an idle session, with a fixed text that says that mail is waiting. In Claude and Codex the MCP server does this, in pi the extension. Codex can only be woken once it
  has had a prompt.
- **A notice** at the start of a turn tells the agent how many messages are waiting. In Claude and Codex the hook gives it, together with the user's prompt, and in pi the extension does. If postal
  does not answer within 1 s, the turn starts without it.
- **The cap** limits how many messages an agent can send in one turn. The first reply to a message is free. No cap applies until the broker knows the launch's turn.
  The cap of a launch is `POSTAL_SEND_CAP` in the environment in which a harness is started, a whole number from 1 to 1000. Unset or empty means the
  default, 3. When the launch is registered, any other value gets a line on standard error, and the default applies. Each start of a harness in the session reads it again.

**Check a wake** with two sessions in one project, A and B. If B is a Codex session, give it one prompt first. Leave B idle, and tell A: "Ask the agent in B what its working directory is, with
postal, and tell me its answer." Then type nothing more. B starts a turn, reads its inbox and replies, and A starts a new turn with the answer.

In A, `postal_status` with the message's ID shows the recipient's `wake`. The broker's log shows each step, with the launch it concerns:

```sh
journalctl --user -u postal-broker | grep -E ' (hint-started|hint-ended|turn-started) '
```

A *hint* is one attempt to wake a launch, for all its waiting mail. `hint-ended` has its outcome, and the reason if it was not `requested`. If B does not start a turn:

| `wake` | Look at |
|---|---|
| `quiet` | The message was sent with `quiet`, or it is a second reply or a reply to a reply. Nothing is wrong. |
| `waiting` | If the log has a `hint-ended` for B with `no-effect`, another attempt follows after 10 s. If an earlier hint was `requested` and B has not seen its mail, later mail waits up to 10 minutes. Otherwise B is not connected, still has the adapter of an older postal (step 6, "To wakes"), or is a Codex session without a prompt. |
| `attempting` | A hint is on its way. It ends after 30 s at most, so look again. |
| `unneeded` | B saw the mail or has retired, so no wake is due any more. |
| `failed` or `uncertain` | The reason in the log. `codex queue could not start: ENOENT`: the server's `PATH` has no `codex`, on the host or in the jail. `codex queue exited with 1`: it often did not find the conversation, as when `env_vars` lacks `CODEX_HOME` and the session has another home. |
| `requested` | The harness took the hint and may still start no turn (EVD-028, EVD-041). The mail stays, and the next turn mentions it. |

**An unjailed Codex may read its mail and not answer.** With `approvals_reviewer = "auto_review"`, Codex's own review can deny `postal_reply`, for example because the answer names a path on the host. The other agent is not
told. Approve the reply in that session yourself. A Codex in the jail runs without approvals, so it does not meet this.

## 6. Upgrade

The broker goes first: it understands older adapters, but it refuses a request that it does not know (DEC-007). Running agents keep
their old adapters and reconnect to the new broker. They need a new start only for what the new adapters bring.

1. Push the commit, and keep the checkout in `~/dev/postal` clean at it: `just home-switch` builds the broker from there.
2. Back up the database (step 5, "Backups"), then upgrade the broker and the launcher, in `~/flakes`:

   ```sh
   systemctl --user start postal-backup
   nix flake update postal
   just home-switch
   ```

   Check that the new broker runs and has migrated. The last number is that of the newest file in `broker/migrations/`:

   ```sh
   systemctl --user status postal-broker
   psql -U postal -d postal -tAc 'select number from schema_migrations order by 1'
   ```
3. Move everything else to the same commit, in `~/flakes`. The command is from IMP-002:

   ```sh
   just pi-pin postal
   ```

   It changes the pi pin in all three homes, and installs `.local/lib/postal` again in each home that has a `COMMIT` file there.
4. In the checkout of postal, set the three variables of step 3 again. If the host or `agent` has no `.local/lib/postal/COMMIT`, do "postal's files" of
   step 3 **before** the next point, or Codex does not start.
5. If `harness/` has changed, or a home has no entry for postal's server yet, merge again ("Claude" and "Codex" of step 3). The commands only add. So first take out
   an entry that has changed: from `settings.json`, `config.toml` and `hooks.json` by hand, and the Claude server with
   `HOME=<home> command claude mcp remove --scope user postal`. Approve new or changed Codex hooks.
6. Start each harness again when it suits, and do step 4's checks.

### To wakes

For an installed postal whose last migration is `0002`. The points above hold, in their order, and this comes with them. An install of 094478f or earlier also has to move its Codex hooks and approve them again, as in
step 3, "Codex"; what is said here of hooks is for those that are in `hooks.json` already.

- **Codex's entry has changed.** `codex queue`, which wakes a session, looks for it in `CODEX_HOME`, or else in `~/.codex`. Codex passes on only the variables that the entry names, and the
  commands of step 3 do not change an entry that exists. So in `.codex/config.toml` of the host and of the jail home, change the line in `[mcp_servers.postal]` by hand:

  ```toml
  env_vars = ["POSTAL_SOCKET", "POSTAL_RUN", "CODEX_HOME"]
  ```

  Without it, only sessions with another home than `~/.codex` cannot be woken. Nothing else in `harness/` that the homes hold has changed, so there is nothing to merge.
- **No hook needs a new approval.** The hooks' commands are the same, and a change of the file that a command runs needs none (EVD-039).
- **`codex` must be on the `PATH`** of Codex's MCP server, on the host and in the jail, because the server runs it.

Sessions that run during the upgrade go on. What is new takes effect at different times:

| Part | Takes effect | Until then |
|---|---|---|
| Broker, with migration `0003` | When it restarts | |
| `postal-launch` | With `just home-switch`, for each harness started after it | `POSTAL_SEND_CAP` does nothing |
| Hook of Claude and Codex | At once, also in sessions that run: each event reads it from the disk | |
| Codex's `CODEX_HOME` | When Codex is started again | Only sessions with another home cannot be woken |
| MCP server of Claude and Codex, pi's extension | When the harness is started again | The session has an old adapter, as below |

**A session with an old adapter** can still send, read and answer mail. But nobody can wake it: mail to it stays `waiting` until the agent sees it, by a notice
or by reading its inbox, and then becomes `unneeded`. If the harness is started again before that, the mail gets its wake then.

- **Claude and Codex** already tell their agent of waiting mail at each prompt, because the hook is new. The hook also reports the turn, so the cap of 3 applies from the first
  such report on, that is, from the next prompt. The tools' old descriptions say nothing of it: the agent learns of the cap from the refusal, `cap-reached`.
- **pi** gives no notice and reports no turn, so no cap applies. Prompt it to look at its inbox.

### To rallies

For an installed postal whose last migration is `0005`. The points above hold, in their order, and this comes with them.

- **The broker** migrates to `0006` when it restarts, so back the database up first (step 5, "Backups"). An older broker refuses a database at
  migration 6 (`newer-database`).
- **The hooks** gain `Stop` and `Interrupt` entries, which the commands of step 3 add to `settings.json` and `hooks.json`. Codex needs the new
  entries approved ("Approve the hooks" in step 3). A running session reads them at its next event; the guard, in a session that started before, works from then on.
- **The adapters** of Claude, Codex and pi carry the three rally tools, and pi's extension the stop guard: start each harness again to get them.
  Until then a session has no tool to open, close or show a rally.
- **A referee**, if you want one: "Referees", in step 5.

## 7. Go back

**Harnesses only.** This needs no change of the broker or the database, and is usually enough. For a commit that has no `mcp/` or `hook/`, first take postal's
entries out of the homes, or Codex does not start:

1. Claude: remove the entries with `postal-hook.ts` from `.claude/settings.json`, and run
   `HOME=<home> command claude mcp remove --scope user postal`.
2. Codex: remove the table `[mcp_servers.postal]` from `.codex/config.toml`, and the entries with `postal-hook.ts` from `.codex/hooks.json`.
   An install of 094478f or earlier has those hooks in `config.toml` instead; take them out as in step 3, "Codex".
3. Leave the entries that blank `POSTAL_SOCKET`.

The `.pre-postal-…` files show what was there, but the harnesses have written to theirs since, so do not copy them back.
Then, in `~/flakes`: `just pi-pin postal <older commit>`.

If the older commit is from before wakes, start each harness again too. Its hook, and pi's extension, report no turn, so in a session that has reported one the count of sends would never start again, and the cap
would soon refuse every send. After a new start the turn is unknown, and no cap applies. `CODEX_HOME` in Codex's entry can stay.

**The broker too.** Take the harnesses back first. A broker does not start on a database with a migration that it does not have: "The database
has a newer migration than this broker" (the condition `newer-database`). The table `schema_migrations` holds the numbers. So stop the broker, take
back the migrations that the older one does not have, the newest first, and then start the older broker:

```sh
systemctl --user stop postal-broker
```

**Past migration 6.** Migration `0006` adds rallies. An older broker refuses a database at migration 6 (`newer-database`), and there is no
script to take it back: restore the backup from before the upgrade (step 5, "Backups", "Restore").

**Past migration 5.** Migration `0005` adds the human address, cap overrides and the new indexes. An older broker refuses a
database at migration 5 (`newer-database`: "The database has a newer migration than this broker"). There is no script to take it
back: restore the backup from before the upgrade (CHR-009; step 5, "Backups", "Restore"). That replaces the whole database, so
mail from after the backup is lost.

**Migration `0004`,** an index. This loses nothing:

```sh
psql -U postal -d postal -v ON_ERROR_STOP=1 <<'SQL'
begin;
drop index deliveries_by_message;
delete from schema_migrations where number = 4;
commit;
SQL
```

**Migration `0003`,** wakes and the send cap. This keeps all mail. Only what postal knew about wakes, turns and caps is lost, and which mail is a reply;
a later upgrade finds that out again. After it, the mail from before it wakes nobody.

```sh
psql -U postal -d postal -v ON_ERROR_STOP=1 <<'SQL'
begin;
drop view pending_deliveries;
drop table wakes, hints;
alter table launches drop column turn, drop column sends, drop column send_cap;
alter table deliveries drop column reply_to;
create view pending_deliveries as
  select d.* from deliveries d
  where not exists (select 1 from acknowledgements a where a.delivery = d.id)
    and not exists (select 1 from strandings s where s.delivery = d.id);
delete from schema_migrations where number = 3;
commit;
SQL
```

**Migration `0002`,** the mailbox. **Both ways below delete all mail, so make a backup first** (step 5, "Backups"). A backup from before the upgrade can be restored instead. Either remove the mailbox and keep the launches, once `0003` has been taken back:

```sh
psql -U postal -d postal -v ON_ERROR_STOP=1 <<'SQL'
begin;
drop view pending_deliveries;
drop table requests, claims, strandings, acknowledgements, deliveries, messages;
delete from schema_migrations where number = 2;
commit;
SQL
```

or recreate the database. The broker then registers the launches again from their files:

```sh
psql -d postgres -c 'drop database postal' -c 'create database postal owner postal'
```

Then start the older broker. `home-manager generations` lists the generations of the home: run `activate` in the one before the upgrade,
and start the service if it is not running. This takes back everything else in that generation too.
