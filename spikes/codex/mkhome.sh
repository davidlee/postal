#!/usr/bin/env bash
# Create the scratch CODEX_HOME. Run it once, before `codex login`.
set -euo pipefail
umask 077

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
home=${SCRATCH:-$HOME/.local/state/postal-spikes}/codex-home

if [[ -e $home/config.toml ]]; then
  echo "$home/config.toml exists; Codex stores its trust answers there, so it is kept" >&2
  exit 1
fi
mkdir -p "$home"

{
  cat <<EOF
cli_auth_credentials_store = "file"
model = "gpt-6-luna"
model_reasoning_effort = "low"

[mcp_servers.postal]
command = "node"
args = ["$repo/spikes/codex/stub.ts"]
env = { CODEX_HOME = "$home" }
env_vars = ["POSTAL_SOCKET"]

# A nested harness finds no socket (DEC-003).
[shell_environment_policy]
set = { POSTAL_SOCKET = "" }
EOF
  for event in SessionStart UserPromptSubmit Stop Interrupt SessionEnd SubagentStart SubagentStop; do
    cat <<EOF

[[hooks.$event]]
[[hooks.$event.hooks]]
type = "command"
command = "node $repo/spikes/hook.ts codex"
timeout = 3
EOF
  done
} > "$home/config.toml"
echo "$home"
