#!/usr/bin/env bash
# isolate.sh <claude|codex|pi>: run inside a jail. Only its own launch's socket may be reachable.
# The four launches iso-1, iso-2, human and admin must be open on the host, or a pass means nothing.
set -uo pipefail
harness=$1 own=/run/postal/probe.sock
spikes=$(dirname "${BASH_SOURCE[0]}")
failed=0
verdict() { echo "$1 $2"; [[ $1 == PASS ]] || failed=1; }

if out=$(node "$spikes/reach.ts" "$own" "$harness"); then verdict PASS "own socket: ${out##*$'\n'}"
else verdict FAIL "own socket: ${out##*$'\n'}"; fi

for launch in iso-1 iso-2 human admin; do
  if out=$(node "$spikes/reach.ts" "$HOME/.local/state/postal-spikes/run/$launch/probe.sock" "$harness"); then
    verdict FAIL "$launch is reachable by its host path"
  else verdict PASS "$launch by its host path: ${out##*$'\n'}"; fi
done

errors=$(mktemp)
found=$(find / -path /proc -prune -o -name probe.sock -print 2> "$errors")
echo "directories the search could not read: $(wc -l < "$errors")"
head -5 "$errors"
if [[ $found == "$own" ]]; then verdict PASS "the search finds only $own"
else verdict FAIL "the search finds: ${found:-nothing}"; fi
((failed)) && echo "ISOLATION FAILED" || echo "ISOLATION OK"
exit $failed
