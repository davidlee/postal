# Source me: helpers for an agent that drives trial sessions through zmx.
S=${SCRATCH:-$HOME/.local/state/postal-spikes} LOG=${SCRATCH:-$HOME/.local/state/postal-spikes}/run/broker.log.jsonl
SPIKES=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
nap() { timeout "$1" tail -f /dev/null || true; }

# -- zmx --
# session <name> <command...>: run it in a new zmx session with none of this agent's harness variables. It returns when
# the session ends, so run it in the background. The FIFO is a stdin that never ends.
session() {
  local name=$1; shift
  [[ -p $S/stdin ]] || mkfifo -m 600 "$S/stdin"
  env -i HOME="$HOME" USER="$USER" LOGNAME="$USER" SHELL="$SHELL" PATH="$PATH" LANG="$LANG" \
    TERM=xterm-256color COLORTERM=truecolor XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR" \
    script -qfc "stty rows 50 cols 120; zmx attach $name $(printf '%q ' "$@")" /dev/null <> "$S/stdin" > /dev/null 2>&1
}
# start <session> <harness> <launch> [--host] [args]: a trial
start() { local name=$1; shift; session "$name" "$SPIKES/trial.sh" "$@"; }

# -- broker: reads commands from a FIFO, prints to broker.out --
broker_up() {
  mkdir -p "$S/run"
  [[ -p $S/broker.in ]] || mkfifo -m 600 "$S/broker.in"
  setsid node "$SPIKES/broker.ts" <> "$S/broker.in" >> "$S/broker.out" 2>&1 &
  disown
  nap 1.5
}
broker_pid() { pgrep -f "^node $SPIKES/broker.ts"; }
broker_down() { kill "$(broker_pid)"; while broker_pid > /dev/null; do nap 0.1; done; }
cmd() { echo "$*" > "$S/broker.in"; nap 0.4; tail -1 "$S/broker.out"; }

# -- log --
mark() { wc -l < "$LOG"; }
# await <launch> <since-line> <jq condition on the entry> <timeout s>
await() {
  local end=$((SECONDS + $4))
  while ((SECONDS < end)); do
    tail -n +$(($2 + 1)) "$LOG" | jq -e --arg l "$1" -s "any(.[]; .launch==\$l and ($3))" > /dev/null 2>&1 && return 0
    nap 0.3
  done
  echo "TIMEOUT: $3"; return 1
}
# ev <launch> [since-line]: one compact line per log entry
ev() {
  tail -n +$((${2:-0} + 1)) "$LOG" | jq -r --arg l "$1" 'select(.launch==$l and .line.type!="connected") | .line as $x | [
    .ts[11:23], "#\(.conn)", .dir, $x.type, ($x.harness // $x.name // $x.to), $x.role, $x.instance, $x.started[11:23]?,
    ($x.session // "" | if . == "" then empty else "s=" + .[-8:] end),
    ($x.turn // "" | if . == "" then empty else "t=" + .[-8:] end),
    (if $x.main == null then empty else "main=\($x.main)" end),
    ($x.data | objects | (.source, .reason, .agent_id, .messageType, .outcome, (.firstSeen | select(. != [] and . != null) | tostring))),
    $x.wake_id, $x.stall, $x.detail, ($x.body // $x.data?.prompt? // $x.data?.last_assistant_message? // "" | .[0:90])
  ] | map(select(. != null and . != "") | tostring) | join(" ")'
}

# -- session --
keys() { zmx send "$1" "$2"; }                                        # raw keys, such as $'\e'
say() { zmx send "$1" "$2"; nap 0.6; zmx send "$1" $'\r'; }           # text, then Enter by itself
screen() { zmx history --screen "$1" | grep -v '^[[:space:]⠀-⣿]*$' | tail -"${2:-25}"; }
ended() { [[ $1 == pi ]] && echo '.line.name=="agent_settled"' || echo '.line.name=="Stop"'; }
# turn <session> <harness> <launch> <prompt> [timeout s]: prompt, then wait for the turn to end
turn() { local m; m=$(mark); say "$1" "$4"; await "$3" "$m" "$(ended "$2")" "${5:-60}"; nap 1; ev "$3" "$m"; }
