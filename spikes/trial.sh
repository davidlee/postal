#!/usr/bin/env bash
# trial.sh <claude|codex|pi> <launch> [--host] [harness argument...]   start a session in its jail, or on the host
# trial.sh <claude|codex|pi> --nested [harness argument...]            run the bare harness once, where it is called
# It sets the whole environment itself. Run it inside a zmx session (see drive.sh).
set -euo pipefail
harness=$1 launch=$2
shift 2
host=
if [[ ${1-} == --host ]]; then host=1; shift; fi

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
scratch=${SCRATCH:-$HOME/.local/state/postal-spikes}
export POSTAL_REPO=$repo

# The cheapest models at the lowest effort. Codex has its own in config.toml.
case $harness in
  claude)
    export CLAUDE_CONFIG_DIR=$scratch/claude-home
    jail=jcl
    flags=(--model haiku --effort low --strict-mcp-config
      --mcp-config "$repo/spikes/claude/mcp.json" --settings "$repo/spikes/claude/settings.json")
    ;;
  codex)
    export CODEX_HOME=$scratch/codex-home
    jail=jcx
    flags=()
    # In a jail the jail is the sandbox, as in the user's own jailed Codex.
    [[ $host ]] || flags=(-c 'sandbox_mode="danger-full-access"' -c 'approval_policy="never"')
    ;;
  pi)
    jail=jpi
    flags=(-ne -e "$repo/spikes/pi/postal-probe.ts" --model llm-gateway/deepseek-flash --thinking off)
    ;;
  *) echo "unknown harness: $harness" >&2; exit 1 ;;
esac

if [[ $launch == --nested ]]; then
  # POSTAL_SOCKET stays as the caller has it: that is what the trial tests.
  prompt='Reply with the single word ready.'
  case $harness in
    codex) exec codex exec "${flags[@]}" "$@" "$prompt" < /dev/null ;;
    claude) exec claude "${flags[@]}" --dangerously-skip-permissions "$@" -p "$prompt" < /dev/null ;;
    pi) exec pi "${flags[@]}" "$@" -p "$prompt" < /dev/null ;;
  esac
fi

umask 077
mkdir -p "$scratch/run/$launch" # a jail can start before the broker
# Its own git repo: $HOME is one too, and Codex would then read ~/.codex as project config.
[[ -d $scratch/clean/.git ]] || git init -q "$scratch/clean"
cd "$scratch/clean"

if [[ $host ]]; then
  export POSTAL_SOCKET=$scratch/run/$launch/probe.sock
  [[ $harness == codex ]] && flags+=(--no-daemon) # jcx adds it itself
  exec "$harness" "${flags[@]}" "$@"
fi
export POSTAL_SOCKET=/run/postal/probe.sock POSTAL_PROBE_SOCKDIR=$scratch/run/$launch
exec direnv exec "$repo" "$jail" "${flags[@]}" "$@" # direnv: the jail built from the current flake.nix
