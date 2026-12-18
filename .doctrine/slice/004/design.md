<!-- doctrine:section sec-1 -->
## 1. What this slice builds, and where it stops

Today no real harness start registers a launch. SL-003 defined what a launcher must do (SL-003 `design.md` §2, "What a launcher must
do") and modelled it in a stub, `tests/launcher.ts`, which only tests start. After this slice, every interactive Claude Code, Codex and
pi that the user starts, jailed or not, becomes a live launch in the broker, and the harness has a reachable socket in `POSTAL_SOCKET`.
Step 4 (mailbox, CLI and agent tools) builds on that.

The work spans three repositories. zmux does not change (zmux DEC-022).

```mermaid
flowchart LR
  subgraph postal["postal (this repo)"]
    launch["postal-launch<br/>registers, prints KEY=VALUE"]
    run["postal-run<br/>POSIX sh runner"]
    zsh["shell/postal.zsh<br/>claude, codex, pi"]
    harness["harness/<br/>claude, codex, pi blanking"]
  end
  subgraph flakes["~/flakes"]
    module["agents/postal-launch.nix<br/>add-runtime snippet"]
    host["root flake: postal input,<br/>overlay, terminal.nix"]
  end
  subgraph homes["harness homes (by hand)"]
    hosthome["~/.claude, ~/.codex, ~/.pi"]
    jailhome["jail homes agent, agent-research"]
  end
  zshrc["~/.config/zsh"]

  zsh -- "ZMX_NEW_RUNNER" --> run
  run -- "runs, reads stdout" --> launch
  module -- "runs on the launching PATH, reads stdout" --> launch
  host -- "installs the package" --> launch
  zshrc -- "sources" --> zsh
  harness -. "merged into" .-> hosthome
  harness -. "merged into" .-> jailhome
```

The diagram shows who calls what. Solid edges are calls or installs. Dotted edges are the hand merge of DEC-015.

**The two start paths.**

```
unjailed:  claude / codex / pi (shell/postal.zsh)
             └─ zmx-new ─► postal-run <harness> <harness> … ─► postal-launch <harness> ; exec harness
jailed:    jcl / jcx / jpi (~/flakes dev-envs)
             └─ zmx-new ─► <name>-direct ─► jailed-<name> ─► add-runtime: postal-launch <harness> --jail-path /run/postal
                                                            ─► exec bwrap … ─► harness
```

In both, `postal-launch` is a child of the session's process: zmx-new, the shorthands and the jail launcher all `exec`, so that process
is the one zmx lists. SL-003 §2 step 2 needs this: the session line whose pid is the launcher or one of its ancestors.

What then holds the session's pid differs:

- **Unjailed:** `postal-run` `exec`s the harness, so the harness is the session's process.
- **Jailed:** the launcher `exec`s bwrap, so the outer bwrap process on the host is the session's process. The harness is bwrap's child
  (PID 2 inside the jail, another pid on the host). bwrap waits for it and exits with it, so the session's process ends when the
  harness does. That is the lifetime invariant the broker relies on: it watches the session's process, whatever runs in it.
- **Inside an existing zmx session:** zmx-new cannot nest. It runs the runner-wrapped command in place, so the session's process is
  the shell the user typed in, and the harness (or bwrap) is its descendant. `postal-launch` still finds the session, because the
  shell is its ancestor.

So the lifetime invariant holds for starts that open their own session, such as a harness started from a terminal outside zmx. It
does not hold for a start in place. That launch stays live after the harness exits, and the broker retires it when the shell exits.
A second start in the same shell registers under the same launch ID with a new `run`, which replaces the first (observed in
PHASE-08; RV-030 F-1).

### Which starts register

A start registers when it reaches `postal-launch` with `POSTAL_SOCKET` unset, inside a zmx session. The two paths reach it
differently, because each uses the classifier it already has:

| start | reaches postal-launch? | why |
|---|---|---|
| zsh `claude` / `codex` / `pi`, interactive (terminal on both ends, no one-shot argv) | yes | zmx-new applies `ZMX_NEW_RUNNER` (`zmx-new.sh:458-470`) |
| zsh function, one-shot (`-p`, `--help`, a leading subcommand such as `codex resume`) or no terminal | no | zmx-new runs it directly, with no runner (`zmx-new.sh:38-58`) |
| `jcl` / `jcx` / `jpi`, any argv, any terminal | yes | the jail launcher's `add-runtime` runs for every start |
| a jail started outside zmx | declined, silently | step 1: no `ZMX_SESSION` |
| any start in an agent's shell | declined, silently | step 1: `POSTAL_SOCKET` is blank there (section 5) |

The paths disagree on one-shots, and this slice accepts that:

- **`codex resume` and other leading subcommands get no launch.** zmx-new counts them as one-shots. Changing that is zmux's classifier,
  which this slice does not touch. `claude --resume` and `pi --continue` are flags, so they do register.
- **A one-shot jail inside a zmx session registers a run** for that session, for example `jcl -p '…'` typed in a zmx shell. The run
  replaces the session's facts until the next start. In this slice nothing reads them but the broker's table, so the cost is a
  misleading row. Step 4, which delivers mail to runs, must decide whether a jail registers only an interactive start. The fix then is a
  test in the `add-runtime` snippet, which no decision here makes harder.

**What the slice does not change.** The registration format and the broker (DEC-006, DEC-009). Steps 1 to 4 of SL-003 §2. zmux.

**Where it stops.**

- Adapters, agent tools and the postal MCP server: step 4. So is Codex's `env_vars` entry for that server (inq-6).
- Running the broker as a service (CHR-007) and its database role (CHR-005).
- Harnesses other than Claude Code, Codex and pi. The shell and eca jails get no launch.
- Starts that use neither the zsh functions nor the jail launchers, such as `command claude`. Such a harness gets no socket, and its
  shell is still blanked (section 5).
- Removing `hcom` from `~/flakes` and `~/.config/zsh`: a `~/flakes` backlog item.

**Accepted limits.** Each is stated where it applies.

- A start can wait up to about 10 s before the harness or jail starts: 5 s for `zmx list`, then 5 s for git (SL-003 §2 limits).
- Seven config files in five homes are merged by hand, and can drift (DEC-015). The install section and VH items 3 and 6 check them.
- A nested start reaches `postal-run` only with a terminal on both ends (the table above). Blanking (section 5) covers the rest.
- The one-shot disagreement between the two paths (the table above).
- A start inside an existing zmx session lives as long as the shell, not the harness, and a re-start there replaces its run (above).

<!-- doctrine:section sec-2 -->
## 2. postal-launch and postal-run

The contract is split across two programs (DEC-013). `postal-launch` runs steps 1 to 4 of SL-003 §2, prints the result as data, and
exits. `postal-run`, a POSIX sh runner, reads that result and replaces itself with the harness. The jail module (section 3) reads the
same output. So one program serves both kinds of launch, and the harness is never a child of Node.

### Files

```
launcher/
├── postal-launch.ts   the program: tests/launcher.ts, without the exec, with --jail-path and the output below
├── postal-launch      sh shim: exec node "${0%/*}/postal-launch.ts" "$@"
└── postal-run         POSIX sh runner
tests/
├── launcher.test.ts   retargeted at launcher/postal-launch.ts
├── run.test.ts        new: postal-run
└── testing.ts         launcherCommand starts sessions through launcher/postal-run
```

`tests/launcher.ts` is moved, not copied: one implementation of the contract. The tests stay in `tests/` with the other end-to-end
tests (inq-2). `tsconfig.json` and `biome.json` add `launcher` and `harness` (section 5) to what they check. ESLint needs no change:
it reads the project through `tsconfig.json` (`projectService`).

### postal-launch

```
postal-launch HARNESS [--jail-path DIR]
```

| outcome | stdout | stderr | exit |
|---|---|---|---|
| registered | three `KEY=VALUE` lines, below | nothing | 0 |
| declined by step 1: no `ZMX_SESSION`, no runtime directory by the broker's rule, or `POSTAL_SOCKET` set | nothing | nothing | 1 |
| failed: a later step failed or timed out | nothing | `postal: no messaging: <why>` | 1 |
| usage: no harness, a harness name the broker refuses, an unknown option, a jail path that is not absolute | nothing | `postal-launch: usage: …` | 2 |

A decline is silent because nothing went wrong: the start is outside zmx, or nested in an agent's shell (DEC-013). Printing there would
add a line to every jail started outside zmx and hide DEC-014's one warning.

On success:

```
POSTAL_SOCKET=/run/postal/postal.sock
POSTAL_RUN=5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5e
POSTAL_LAUNCH_DIR=/run/user/1000/postal/launches/postal.2@1707857-1797296380
```

- `POSTAL_SOCKET` is the socket's path as the harness will see it. With `--jail-path DIR` it is `DIR/postal.sock`. Without it, it is the
  host path, `POSTAL_LAUNCH_DIR/postal.sock`.
- `POSTAL_LAUNCH_DIR` is the launch's directory on the host, for the jail module to bind. `postal-run` ignores it.
- `--jail-path` makes `confinement` `jailed`; without it, `unjailed`. Both socket paths are checked against the 107-byte limit, as SL-003
  §2 asks.
- **Every value is checked before the registration is written.** None may be empty or hold a control character, and each path must be
  absolute. A failed check is a failure: one stderr line, exit 1, and no registration. The launch ID and the broker's field rules
  already exclude control characters, but the runtime directory comes from the environment (`POSTAL_RUNTIME_DIR` or
  `XDG_RUNTIME_DIR`), and the stub checks only that it is absolute. A newline there would otherwise publish a registration and then
  split a line for the reader.
- The lines are printed only after the registration file is in place. A failure prints nothing on stdout, so no reader sees half a
  result.
- **The rule for readers.** Only exit 0 means a result. On exit 0 the output has exactly the three keys, once each. A reader still
  requires the keys it uses to be present and not empty, and otherwise treats the start as a failure. It ignores keys it does not know,
  so a later field needs no change in the readers.

**Step 1 and the runtime directory.** Step 1 asks for a runtime directory by the broker's rule: `POSTAL_RUNTIME_DIR` if set and not
empty, else `XDG_RUNTIME_DIR/postal` (`broker/runtime-files.lisp:37-46`). SL-003 §2 says "`XDG_RUNTIME_DIR` is set", and its
"Files" section adds that `POSTAL_RUNTIME_DIR` replaces the path for tests and development. The stub already follows the broker's rule,
and this slice keeps it: `POSTAL_RUNTIME_DIR` alone is enough.

The code keeps the stub's structure: step 1 is a pure function of the environment, steps 2 to 4 throw on failure, and `Settings`
(`limit`, `proc`) is still changed only by tests.

```ts
/** What a successful registration gives its reader. */
export interface Registered {
  socket: string; // as the harness sees it
  run: string;
  launchDirectory: string; // on the host
}

/** Steps 1 to 4. Undefined when step 1 declines; throws when a later step fails. */
export function register(
  harness: string,
  jailPath: string | undefined,
  settings?: Partial<Settings>,
): Registered | undefined;

/** The program: parses argv, calls register, prints, and returns the exit code. */
export function main(argv: readonly string[], settings?: Partial<Settings>): 0 | 1 | 2;
```

Step 1 reads the environment that `postal-launch` was given. It must see `POSTAL_SOCKET` exactly as the caller had it. That is why
`postal-run` must not change the environment first.

### postal-run

```
postal-run HARNESS COMMAND [ARGUMENT...]
```

```sh
#!/bin/sh
# postal-run — start a harness as a postal launch (SL-003 design §2, DEC-013).
# postal-launch sees this environment unchanged: a blank POSTAL_SOCKET marks a
# nested start (DEC-003). The harness never inherits the two variables from here.
if [ $# -lt 2 ]; then
  printf 'postal-run: usage: postal-run HARNESS COMMAND...\n' >&2
  exit 2
fi
harness=$1
shift

socket='' run=''
if output=$(postal-launch "$harness"); then
  while IFS= read -r line; do
    case $line in
      POSTAL_SOCKET=*) socket=${line#*=} ;;
      POSTAL_RUN=*) run=${line#*=} ;;
    esac
  done <<EOF
$output
EOF
fi

unset POSTAL_SOCKET POSTAL_RUN
if [ -n "$socket" ] && [ -n "$run" ]; then
  POSTAL_SOCKET=$socket POSTAL_RUN=$run
  export POSTAL_SOCKET POSTAL_RUN
fi
exec "$@"
```

The rules this keeps:

1. `postal-launch` runs from PATH, with this environment unchanged. Its stderr goes straight to the terminal.
2. Its stdout is read line by line as `KEY=VALUE`, split at the first `=`, with no `eval`. Only `POSTAL_SOCKET` and `POSTAL_RUN` are
   kept.
3. Both variables are removed from the environment. They are set again only if `postal-launch` exited 0 and gave both.
4. COMMAND is `exec`ed in every case. A missing `postal-launch` is a broken install: sh reports it on stderr (DEC-105, "broken fails
   loudly"), and the harness still starts.

`postal-run` finds `postal-launch` on PATH, as the jail module does (DEC-014). The package puts both in the same `bin/`, and tests can
put a fake first on PATH.

Signals: `postal-run` is started by zmx, not by Node, so the harness gets the signal dispositions it would have got anyway. Node's
ignored SIGPIPE and SIGXFSZ stay in `postal-launch`, which exits before the harness starts.

```mermaid
sequenceDiagram
  participant Z as zmx session process
  participant R as postal-run (same pid)
  participant L as postal-launch (child)
  participant H as harness (same pid)
  Z->>R: exec postal-run claude claude …
  R->>L: run, with the environment unchanged
  L->>L: step 1: ZMX_SESSION set, POSTAL_SOCKET unset?
  L->>L: steps 2-4: zmx list, git, write registration
  L-->>R: stdout KEY=VALUE, exit 0
  R->>H: exec claude …, POSTAL_SOCKET and POSTAL_RUN set
```

The pid that zmx lists for the session is `postal-run`'s, and the harness keeps it. `postal-launch` finds that pid as its parent, which
SL-003 §2 step 2 allows.

### The shim

`launcher/postal-launch` is two lines of sh: it runs `node` on `postal-launch.ts` from the shim's own directory. In the repository that
uses the `node` on PATH (Node 24, from the dev tools). It must be run by its real path, not through a symlink, because `$0` names
the link. The flake package replaces both with store paths at build time
(`substituteInPlace`), so an installed `postal-launch` runs the Node it was built with, whatever PATH holds. That matters because the
jail module runs it on the launching PATH.

### How the tests reach it

The test host gives a launcher a PATH that holds only what it may use (`tests/testing.ts:298-307`). It gains two entries:

- `node`, linked to the Node that runs the tests, so the real shim works.
- `postal-launch`: for ordinary cases, a two-line script that `exec`s `launcher/postal-launch` by its absolute path. Never a symlink:
  the shim finds `postal-launch.ts` beside `$0`, and a link would make `$0` the test's `bin/`. A case that needs other `Settings` (a short `limit`, a fake
  `proc`) writes a small script in its place instead, which runs `main(argv, settings)` through `node --eval`, as `launcherCommand` does
  today.

Ordinary sessions start through `launcher/postal-run`, so they exercise the runner, the shim and the program together. Cases about the
output alone run `postal-launch` directly and read its stdout and exit code.

<!-- doctrine:section sec-3 -->
## 3. Jailed launches

A jail registers from its launcher, on the host, before bwrap starts (DEC-014). The launcher already runs `add-runtime` snippets there:
bash text that runs in the launching shell's environment and appends bwrap arguments to `RUNTIME_ARGS`
(`~/flakes/agents/jailed-agents.nix:142-144`, flakes DEC-110). The zmx state relay is the precedent (`agents/zmx-state-relay.nix:73-82`).

### The module

`~/flakes/agents/postal-launch.nix`, in the shape of `zmx-state-relay.nix`:

```nix
# Postal: register the jail's harness as a launch (postal SL-004, DEC-014).
# postal-launch comes from the launching PATH, as zmx does for the zmx state
# relay; agents/ takes no postal input.
{
  combinators,
  harness, # "claude", "codex" or "pi": the name the broker records
}: let
  jailDir = "/run/postal";
in {
  inherit jailDir;
  options = with combinators; [
    (add-runtime ''
      if ! command -v postal-launch > /dev/null; then
        printf 'postal: postal-launch not found; no messaging\n' >&2
      elif postal_out=$(postal-launch ${harness} --jail-path ${jailDir}); then
        postal_socket=''' postal_run=''' postal_dir='''
        while IFS= read -r postal_line; do
          case $postal_line in
            POSTAL_SOCKET=*) postal_socket=''${postal_line#*=} ;;
            POSTAL_RUN=*) postal_run=''${postal_line#*=} ;;
            POSTAL_LAUNCH_DIR=*) postal_dir=''${postal_line#*=} ;;
          esac
        done <<< "$postal_out"
        if [ -z "$postal_socket" ] || [ -z "$postal_run" ] || [ -z "$postal_dir" ]; then
          printf 'postal: postal-launch gave no complete result; no messaging\n' >&2
        elif [ ! -d "$postal_dir" ]; then
          printf 'postal: launch directory %s is missing; no messaging\n' "$postal_dir" >&2
        else
          RUNTIME_ARGS+=(--ro-bind-try "$postal_dir" ${jailDir})
          RUNTIME_ARGS+=(--setenv POSTAL_SOCKET "$postal_socket" --setenv POSTAL_RUN "$postal_run")
        fi
      fi
    '')
  ];
}
```

The empty assignments are written `''` (Nix `'''`), as in `postal-run`: the launcher's `writeShellApplication` runs shellcheck, which
refuses `name=` followed by another word (SC1007; ledger C-19).

What the snippet keeps:

- **It warns when `postal-launch` is missing, inside zmx or not** (DEC-014). An enabled jail expects messaging, so a missing command is
  a broken install, not an absent layer. A jail that should not expect it sets `postalHarness = null` (below). Outside zmx,
  `postal-launch` itself declines silently.
- **A failure never stops the jail.** The launcher is a `writeShellApplication`, with `set -euo pipefail`. `postal-launch` is called as
  an `if` condition, so its exit 1 does not end the script. Its own stderr line, if any, reaches the terminal unchanged.
- **bwrap would refuse a missing bind source**, and then the jail would not start. So the snippet checks that the reported directory
  exists before it adds anything, and binds with `--ro-bind-try`. If the directory disappears between the check and the mount, bwrap
  mounts nothing, and the harness starts with a socket path that leads nowhere. That is the same outcome as a broker that is not
  running.
- **The bind is the launch's directory, read-only**, never the socket file and never the runtime directory as a whole. flakes DEC-076
  and DEC-077 (bind a socket's directory read-only) and DEC-121 (never all of `$XDG_RUNTIME_DIR`) are the precedents; DEC-110 is why
  it is a runtime argument. The broker creates `postal.sock` in it after the jail starts. The jail sees the socket appear because the
  directory, not the file, is bound.
- **`--setenv` is visible in `/proc/<pid>/cmdline`** (`jailed-agents.nix:20-22`: "treat argv as public"). The socket path and the run
  ID are not secrets. The run ID lets a reader claim to be that run when it says `hello`. Any host process can already read the
  registration files, so this exposes nothing new.
- **The reader follows section 2's rule:** a result only on exit 0, all three keys present and not empty, unknown keys ignored. An
  incomplete result on exit 0 is a broken `postal-launch`, so it warns.

### Wiring

`makeJailedAgent` (`jailed-agents.nix:561`) gains one argument:

```nix
    # The harness name postal records for this jail (postal-launch.nix), or
    # null for none. Dropped with the other host facilities when
    # hostIntegrations is false.
    postalHarness ? null,
```

```nix
    ++ lib.optionals (hostIntegrations && postalHarness != null)
      (import ./postal-launch.nix {
        inherit (jail) combinators;
        harness = postalHarness;
      }).options
```

The named makers set it, so the production jails need no change in `dev-envs`. They are generated at `jailed-agents.nix:741`, one per
agent. Each passes its own agent's name as the default, before the caller's arguments:

```nix
lib.nameValuePair "makeJailed${capitalise name}" (args:
  makeJailedAgent ({
    inherit name agent;
    postalHarness = if lib.elem name ["claude" "codex" "pi"] then name else null;
  } // args))
```

The default is computed from the maker, not from `args.name`, so `jailed-pi-research` (`makeJailedPi { name = "pi-research"; }`)
still registers as `pi`.

`makeJailedAgent` asserts at evaluation that a non-null `postalHarness` matches `[a-z][a-z0-9-]*`, as it does for `homeName`, so a
bad name fails the build rather than every start (RV-029 F-1).

| jail (`dev-envs/flake.nix:151-177`) | made by | `postalHarness` | home |
|---|---|---|---|
| `jailed-claude` | `makeJailedClaude` | `"claude"` | `agent` |
| `jailed-codex` | `makeJailedCodex` | `"codex"` | `agent` |
| `jailed-pi` | `makeJailedPi` | `"pi"` | `agent` |
| `jailed-pi-research` | `makeJailedPi` | `"pi"` | `agent-research` |
| `jailed-shell` | `makeJailedAgent` | `null` | `agent` |
| `jailed-eca` (`features/agents.nix`) | `makeJailedEca` | `null` | `agent` |
| declared jails (`dev-envs/flake.nix:187`) | `makeJailedPi` | `"pi"`, but `hostIntegrations = false` drops it | ephemeral |

Declared jails stay out because `hostIntegrations = false` drops every host facility (flakes DEC-131, REQ-031), whatever
`postalHarness` says.

One argument names the harness and turns the module on or off. A separate on/off switch would need the harness name anyway. A jail
that should not expect messaging sets `postalHarness = null`, and then nothing runs and nothing warns (DEC-014).

```mermaid
flowchart TD
  start["jail launcher (bash, host)"] --> found{"postal-launch on PATH?"}
  found -- no --> warn["stderr: postal-launch not found"] --> bwrap["exec bwrap"]
  found -- yes --> call["postal-launch HARNESS --jail-path /run/postal"]
  call -- "exit 1 (declined: silent; failed: its own line)" --> bwrap
  call -- "exit 0" --> check{"three keys, directory exists?"}
  check -- no --> warn2["stderr: incomplete result or missing directory"] --> bwrap
  check -- yes --> args["RUNTIME_ARGS += ro-bind-try, setenv x2"] --> bwrap
```

This shows the jail launcher's choices before bwrap, for a jail with `postalHarness` set. Every branch ends in the jail starting. Only
the last one gives the jail messaging.

### ~/flakes governance

- **SPEC-003**, by revision, as IMP-070 added the zmx state row:
  - § What each surface gets: `| postal launch: the launch's directory at /run/postal, read-only; POSTAL_SOCKET, POSTAL_RUN | yes, for
    Claude, Codex and pi | no | no |`.
  - § Degrade and refuse: four rows. `postal-launch` present, outside zmx: no messaging, silent (it declines at step 1).
    `postal-launch` missing, inside zmx or not: one warning, no messaging.
    `postal-launch` failing: its own line, no messaging. An incomplete result or a missing directory: one warning, no messaging. All
    are caught by `checks.postal-launch`.
- **No host-facts row** (flakes DEC-109). `/run/postal` is a path inside the jail, a constant of the module, like `/run/zmx-state`.
- **`agents/README.md`**: a "Postal launch" section after "zmx state relay" (`README.md:591-611`).

<!-- doctrine:section sec-4 -->
## 4. Installing on the host

### The package

Postal's flake gains `packages.<system>.postal-launcher`, for the two Linux systems only. `postal-launch` reads `/proc` and is useless
elsewhere. `dev-tools` and the devShell stay as they are.

```
$out/bin/postal-launch               the shim, with node and the .ts path replaced by store paths
$out/bin/postal-run                  as in the repository
$out/lib/postal/postal-launch.ts
$out/share/postal/postal.zsh         from shell/postal.zsh
```

```nix
postal-launcher = pkgs.stdenvNoCC.mkDerivation {
  pname = "postal-launcher";
  version = "0.1.0";
  src = ./.; # the flake's tracked files
  dontBuild = true;
  installPhase = ''
    install -Dm444 launcher/postal-launch.ts $out/lib/postal/postal-launch.ts
    install -Dm555 launcher/postal-launch $out/bin/postal-launch
    install -Dm555 launcher/postal-run $out/bin/postal-run
    install -Dm444 shell/postal.zsh $out/share/postal/postal.zsh
    substituteInPlace $out/bin/postal-launch --replace-fail \
      'exec node "''${0%/*}/postal-launch.ts"' \
      "exec ${pkgs.nodejs_24}/bin/node $out/lib/postal/postal-launch.ts"
  '';
  # Starts the real program once: Node, type stripping and every import load.
  doInstallCheck = true;
  installCheckPhase = ''
    status=0; $out/bin/postal-launch > /dev/null 2>&1 || status=$?
    [ "$status" -eq 2 ] # no harness: a usage error
  '';
};
```

The shim's one `exec` line is replaced whole, so nothing else in the file can match. `postal-launch.ts` imports only Node's own
modules, so the package needs no `node_modules`. The install check proves it: with no arguments the program loads every import and
exits 2.

`postal-run` needs no substitution. The build's fixup points its `#!/bin/sh` at the store's sh. It finds `postal-launch` on PATH, which the package's `bin/` provides.

### ~/flakes

Home Manager does not read `flake.overlays`. It applies the list in `hosts.nix`'s `homeModule` (`hosts.nix:101-110`), which is where
zmux's overlay and the host agents overlay sit. The `utils` terminal feature is also enabled on Draupnir, a darwin host
(`features/profiles/personal.nix:45`), and the package exists only for Linux. So:

| file | change |
|---|---|
| `flake.nix` | input `postal = { url = "github:davidlee/postal"; inputs.nixpkgs.follows = "nixpkgs"; };` |
| `overlays/postal.nix` | new, in the shape of `overlays/agents-host.nix`: `{inputs}: system: _: _: inputs.nixpkgs.lib.optionalAttrs ((inputs.postal.packages.${system} or {}) ? postal-launcher) { inherit (inputs.postal.packages.${system}) postal-launcher; }`. The guard tests the package itself: postal exports `dev-tools` for darwin too, so a test of the system alone would pass there and expose an attribute that throws |
| `hosts.nix` | `homeModule`'s overlay list gains `(postalOverlay system)`, after `agentsHostOverlay` |
| `features/terminal.nix` | the `utils` list gains `++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [postal-launcher]`, with the comment "registers harness starts with postal (postal-launch, postal-run)" |

Checks, in `hosts.nix` `factoryChecks` (`checks.factories`), evaluation only: a Linux home's `home.packages` holds
`postal-launcher`; Draupnir's home still evaluates; and on `aarch64-darwin` the overlaid package set has no `postal-launcher`
attribute. No check builds the package to look in its `bin/` (the user's decision, ledger C-28): a broken binary is noticed in use, and
postal's own install check runs `postal-launch`.

The postal repository is public, so a `github:` input works for anyone who builds `~/flakes`. `agents/` takes no postal input
(section 3).

**Order of work.** The input needs a pushed commit. With the user's consent, postal was pushed when the `~/flakes` input phase began
(PHASE-06), not at slice end, so `~/flakes` locks a real commit and the pi pin names one (ledger C-29). `~/flakes` locked the input
and committed the lock alone as `chore: bump postal to d883e00`.

postal is one of `~/flakes`' dev checkouts (`bin/dev-checkouts`, as the other inputs developed in a local checkout): its read-only
recipes, `just test` included, build postal from the local checkout, and `bin/upgrade` pushes postal and locks it again with the rest.
`just test`'s lock check still refuses a local source in `flake.lock`.

### Shell functions

Postal ships `shell/postal.zsh`, installed as `share/postal/postal.zsh` (inq-7):

```zsh
# Harness functions that start each harness as a postal launch (postal SL-004).
# Sourced by the user's zsh setup. zmx-new and ZMX_NEW_RUNNER, an argv prefix
# word-split by zmx-new, are zmux's (zmux README). The Codex TUI runs with
# --no-daemon, and only the TUI: a leading flag would hide a subcommand from
# zmx-new, and a subcommand gets no runner (zmux IMP-006).
claude() { ZMX_NEW_RUNNER='postal-run claude' zmx-new claude "$@" }
codex() {
  case ${1-} in
    '' | -*) ZMX_NEW_RUNNER='postal-run codex' zmx-new codex --no-daemon "$@" ;;
    *) zmx-new codex "$@" ;;
  esac
}
pi() { ZMX_NEW_RUNNER='postal-run pi' zmx-new pi "$@" }
```

`ZMX_NEW_RUNNER` is set for one call only, so nothing else in the shell sees it. The functions replace `hcom-run`: the harnesses no
longer join an hcom mailbox. `hcom()` itself stays.

`~/.config/zsh/functions.zsh` drops its own `claude` and `codex` (lines 189-201), and sources postal's file. It finds the file through
the installed command, so the path does not depend on which profile holds the package:

```zsh
# claude, codex and pi start through postal-run (postal SL-004).
if (( $+commands[postal-run] )); then
  postal_zsh=${commands[postal-run]:A:h:h}/share/postal/postal.zsh
  [[ -r $postal_zsh ]] && source $postal_zsh
  unset postal_zsh
fi
```

Without the package, the shell has no `claude`, `codex` or `pi` functions, and each name runs the plain command. That is a quieter
degrade than the jail's warning. The jail warns because a jail is expected to have messaging (DEC-014), while a host without the package
is a host where postal is not installed.

<!-- doctrine:section sec-5 -->
## 5. Blanking the agent's shell

An agent's shell must see `POSTAL_SOCKET` set and empty (DEC-003, extended 2026-12-16). Then a harness started from that shell
declines at step 1, and an agent cannot use the socket of the harness it runs under. This must hold whether or not the harness itself
registered, so it lives in static harness config, not in the launchers (DEC-015). Each piece below comes from an SL-002 spike that
proved it (research fact 10).

### The pieces

```
harness/
├── claude/settings.json   a fragment, merged into settings.json
├── codex/config.toml      a fragment, merged into config.toml
└── pi/postal.ts           a pi extension, installed by a git pin
```

**Claude Code.** A `SessionStart` hook appends `export POSTAL_SOCKET=` to `$CLAUDE_ENV_FILE`, which Claude sources before each shell
command (spike: `spikes/hook.ts:56-59`). With no matcher, it runs on every kind of session start: startup, resume, clear and compact.
The command is inline, so the fragment names no file and works the same in a jail home.

```json
{
  "hooks": {
    "SessionStart": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "[ -z \"${CLAUDE_ENV_FILE:-}\" ] || printf 'export POSTAL_SOCKET=\\n' >> \"$CLAUDE_ENV_FILE\""
          }
        ]
      }
    ]
  }
}
```

**Codex.** Codex sets the variable for every shell it starts (spike: `spikes/codex/mkhome.sh:27-29`):

```toml
# postal: a nested harness finds no socket (DEC-003).
[shell_environment_policy]
set = { POSTAL_SOCKET = "" }
```

**pi.** An extension keeps the harness's own value for step 4's adapter, then blanks the process environment that the agent's shells
inherit (spike: `spikes/pi/postal-probe.ts:7-10`). `/new`, `/resume` and `/fork` load extensions again in the same process, so the kept
value is stored on `globalThis`, and only the first load sets it.

```ts
// postal: the agent's shell inherits this process's environment, so the
// variable is blanked (DEC-003). Step 4's adapter reads the kept value.
declare global {
  var postalSocket: string | undefined;
}
globalThis.postalSocket ??= process.env["POSTAL_SOCKET"] ?? "";
process.env["POSTAL_SOCKET"] = "";

export default function postal(): void {
  // Loading the extension does the work; pi needs a default export.
}
```

The `declare global` augmentation types the kept value without a type assertion, and the comment keeps the function from being
empty; postal's lint refuses both (ledger C-34).

The extension is installed by a git pin, `git:github.com/davidlee/postal@<commit>`, in each pi `settings.json`, as zmux and pi-zmx are
pinned today (inq-9). pi finds the extension through postal's `package.json`, as it does for zmux's:

```json
"keywords": ["pi-package"],
"pi": { "extensions": ["./harness/pi/postal.ts"] }
```

**pi's blanking depends on the extension loading.** pi starts even when a pinned package fails to install or load, and then its
shells keep `POSTAL_SOCKET` as the harness got it. A nested start from such a shell would register over the outer run. This is a
stated limit, and VH item 3 checks it in every pi home, on the first start after the pin is added.

**Assumption, to check first, through the real pin in a fresh jail home:** pi installs a git package without trouble from postal's `devDependencies` (eslint, TypeScript and
others). zmux has none, so its pin does not show this. If pi runs a full `npm install` on the clone, the install is slow but still works,
because the extension imports nothing. If it fails, the fallback is to pin a path inside the repository, or to ship the extension in a
small package of its own. Either is a change to the install section only.

### Where they go

Seven files in five homes, merged by hand (DEC-015):

| home | Claude `settings.json` | Codex `config.toml` | pi `settings.json` |
|---|---|---|---|
| host (`~`) | merge the hook | add the table | add the pin |
| jail home `agent` | merge the hook | add the table | add the pin |
| jail home `agent-research` | — | — | add the pin; it has no `packages` list yet |

Today none of these files has a `SessionStart` hook or a `shell_environment_policy` table, so each merge only adds. Jail homes are
`~/.local/share/jail.nix/home/<name>`. The shell and eca jails share `agent`, so they get the config too. That is harmless: they start
no launch, and a blank `POSTAL_SOCKET` only stops a launch.

### The install section

A new `docs/install.md` holds the steps for both kinds of home, in the order a reader does them:

1. `~/flakes`: the input, the overlay and `features/terminal.nix` (section 4), then rebuild.
2. `~/.config/zsh`: source `postal.zsh` and drop the old functions (section 4).
3. Each home in the table: merge the fragments, pin the extension, and for Codex trust the change if Codex asks.
4. Check: VH items 3 and 6 (SL-004 notes).

`docs/harness-capabilities.md` gets one line in its Codex section: the postal MCP server's `env_vars` must name `POSTAL_SOCKET` and
`POSTAL_RUN`, for step 4 (inq-6).

<!-- doctrine:section sec-6 -->
## 6. Tests and code impact

### Levels

| level | where | runs in |
|---|---|---|
| program and runner | `tests/launcher.test.ts`, `tests/run.test.ts` | postal's gate (`test-e2e`) |
| end to end, through the real runner and shim | `tests/end-to-end.test.ts` | postal's gate |
| blanking pieces | `tests/blanking.test.ts` | postal's gate |
| package | `postal-launcher`'s install check | `nix build .#postal-launcher` |
| jail module | `agents/postal-launch-test.nix`, with the fake bwrap | `~/flakes` `just test`, `checks.postal-launch` |
| real harnesses | VH items 1-6 (SL-004 notes) | by hand, with `just run "$XDG_RUNTIME_DIR/postal"` |

`postal-run` and the shim are POSIX sh, so `shellcheck` joins the dev tools and the gate gets a `lint-sh` part for `launcher/postal-run`
and `launcher/postal-launch`. `shell/postal.zsh` is zsh, which shellcheck does not read; `zsh -n` checks its syntax in the same part.

### Key tests

**`tests/launcher.test.ts`** keeps every existing case (`launcher.test.ts:62-605`), now through `postal-run`. It adds:

- prints the three keys, and only after the registration file is in place
- with `--jail-path`, reports the socket inside the jail, records `jailed`, and checks both paths' lengths
- declines silently, with exit 1, outside zmx, without a runtime directory, and with `POSTAL_SOCKET` set but blank
- fails with exit 1 and one stderr line, writing no registration, when the runtime directory holds a newline
- exits 2 for no harness, a harness name the broker refuses, an unknown option, and a relative jail path
- accepts `POSTAL_RUNTIME_DIR` without `XDG_RUNTIME_DIR`

**`tests/run.test.ts`**, with a fake `postal-launch` first on PATH:

- gives postal-launch the environment unchanged, a blank `POSTAL_SOCKET` included
- sets both variables from a successful result, and passes the arguments intact
- starts the harness with neither variable after a decline, a failure, or a missing postal-launch, removing any it inherited
- does not evaluate a value: `$(…)` in a value stays text
- ignores unknown keys, and treats a result without both keys as a failure
- keeps its pid for the harness
- exits 2 with fewer than two arguments

**`tests/end-to-end.test.ts`** keeps its cases. Its sessions now start through `postal-run`, so a live launch, a reachable socket and
retirement are proven through the shipped runner, shim and program together.

**`tests/blanking.test.ts`:**

- the Claude hook's command, run by `sh` as Claude runs it, appends `export POSTAL_SOCKET=` to `$CLAUDE_ENV_FILE`, and does nothing
  without it
- the pi extension blanks `process.env.POSTAL_SOCKET` and keeps the first value; a second load keeps it
- the Codex fragment holds the table and the key (a text check; VH item 6 proves Codex reads it)

**`agents/postal-launch-test.nix`**, in the shape of `zmx-state-relay-test.nix`, with stub `postal-launch` scripts on PATH. The
jails under test are built by the production makers, not by importing the module directly, so the test fails if the wiring is
missing:

- `makeJailedClaude {}`, `makeJailedCodex {}`, `makeJailedPi {}` and `makeJailedPi { name = "pi-research"; }` each call
  `postal-launch` with their harness name (`claude`, `codex`, `pi`, `pi`)
- success: `--ro-bind-try DIR /run/postal` and both `--setenv` pairs on the bwrap line
- failure: the stub's stderr line passes through, no postal arguments, and the jail starts
- missing: one warning on stderr, no postal arguments, and the jail starts, inside zmx and outside it
- present, outside zmx: `postal-launch` is called and declines, with no warning and no postal arguments
- an incomplete result, and a reported directory that does not exist: one warning, no postal arguments, and the jail starts
- off: `makeJailedAgent` for the shell, `makeJailedPi { postalHarness = null; }`, and `makeJailedPi { hostIntegrations = false; }`
  each make no call and print no warning, with `postal-launch` missing

**`~/flakes` host evaluation** (`checks.factories`): a Linux home's `home.packages` holds `postal-launcher`; Draupnir's home
evaluates; the `aarch64-darwin` overlay exposes no `postal-launcher` (section 4). Evaluation only; nothing builds the package there.

### Code impact

**postal**

| path | change |
|---|---|
| `launcher/postal-launch.ts` | moved from `tests/launcher.ts`. Drops `start` and the exec; adds `--jail-path`, output, value checks, `main` |
| `launcher/postal-launch`, `launcher/postal-run` | new, sh |
| `shell/postal.zsh` | new |
| `harness/claude/settings.json`, `harness/codex/config.toml`, `harness/pi/postal.ts` | new |
| `tests/testing.ts` | `launcherCommand` starts through `postal-run`; the test PATH gains `node` and `postal-launch` |
| `tests/launcher.test.ts`, `tests/end-to-end.test.ts` | retargeted, new cases |
| `tests/run.test.ts`, `tests/blanking.test.ts` | new |
| `flake.nix` | `packages.<linux>.postal-launcher`; `shellcheck` in the tools |
| `justfile` | `lint-sh` part in the gate |
| `package.json` | `pi-package` keyword and `pi.extensions` |
| `tsconfig.json`, `biome.json` | include `launcher` and `harness` (ESLint follows `tsconfig.json`) |
| `docs/install.md` | new |
| `docs/development.md` | the package build line, `launcher/` in the layout, the launcher and its tests |
| `docs/harness-capabilities.md` | one Codex line, for step 4 |

**~/flakes**

| path | change |
|---|---|
| `agents/postal-launch.nix` | new module |
| `agents/jailed-agents.nix` | `postalHarness ? null`; wiring; the named makers' default (`:741`) |
| `agents/postal-launch-test.nix`, `agents/flake.nix` checks, `justfile` | new check, and run by `just test` |
| `agents/README.md` | "Postal launch" section |
| `flake.nix`, `overlays/postal.nix`, `hosts.nix` `homeModule`, `features/terminal.nix` | input, overlay, Linux-only package |
| `.doctrine/spec/tech/003/spec-003.md` | postal row and the four degrade rows of section 3, by revision |

**Elsewhere:** `~/.config/zsh/functions.zsh` (section 4), and the seven files in the five homes (section 5), by hand. zmux: none.

### Left for later

- Step 4: adapters and agent tools, the postal MCP server and its Codex `env_vars`, and reading the pi extension's kept socket.
- Step 4 decides whether a jail registers a one-shot start (section 1).
- Step 4 accounts for starts in place before it delivers mail to a run: such a launch outlives its harness (section 1).
- `codex resume` and other subcommands get no launch until zmux's classifier changes (section 1).
- IMP-002: one command to bump pi pins in every home.
- A `~/flakes` backlog item: remove `hcom` packages and the `hcom-run` path.

