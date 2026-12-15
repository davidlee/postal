#!/usr/bin/env bash
# trial.sh <codex|inbox|rewake|channel|stop-block> <launch>
# Start one host trial from any terminal. It sets everything itself. The broker must have the launch open.
set -euo pipefail
variant=$1 launch=$2
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
scratch=${SCRATCH:-$HOME/.local/state/postal-spikes}
export POSTAL_REPO=$repo
export POSTAL_PROBE_STATE=$scratch/run/$launch POSTAL_PROBE_SOCKET=$scratch/run/$launch/probe.sock
[[ -S $POSTAL_PROBE_SOCKET ]] || { echo "launch $launch is not open in the broker" >&2; exit 1; }

# Its own git repo: $HOME is one too, and Codex would then read ~/.codex as project config.
[[ -d $scratch/clean/.git ]] || git init -q "$scratch/clean"
cd "$scratch/clean"

mcp=(--mcp-config "$repo/spikes/claude/mcp.json")
case $variant in
  codex) CODEX_HOME=$scratch/codex-home exec codex --no-daemon ;;
  inbox) export POSTAL_STUB_MODE=inbox ;;
  channel)
    export POSTAL_STUB_MODE=channel
    mcp+=(--dangerously-load-development-channels server:postal)
    ;;
  rewake | stop-block) mcp=() ;;
  *) echo "unknown variant: $variant" >&2; exit 1 ;;
esac
CLAUDE_CONFIG_DIR=$scratch/claude-home exec claude --strict-mcp-config \
  --settings "$repo/spikes/claude/settings-$variant.json" "${mcp[@]}"
