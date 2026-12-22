# postal: see `just --list`, and docs/development.md.
set shell := ["bash", "-uc"]

# Names the throwaway cluster and its database (`dev-db`, from dev-envs).
export DEV_DB_NAME := "postal"

# ASDF finds only the broker here. No trailing colon: the Nix sbcl wrapper
# prepends its own registry and already inherits the default.
export CL_SOURCE_REGISTRY := justfile_directory() + "/broker/"

sbcl := "sbcl --noinform --non-interactive --eval '(require :asdf)'"

# Seconds the whole gate may take (POL-001). Over budget is reported, not failed:
# a busy machine runs slower.
gate-budget := "30"

# list the recipes
default:
  @just --list

# install the TypeScript tools; package-lock.json is committed
[group('dev')]
deps:
  @npm ci

# format the TypeScript and JSON
[group('dev')]
fmt:
  @biome format --write .

# -- checks --

# everything that must be green (POL-001); `doctrine check gate` runs it
[group('check')]
gate:
  @just lint-lisp db-up gate-parts && t=$SECONDS && \
    echo "gate: $t s, $( ((t > {{gate-budget}})) && echo OVER || echo within) its {{gate-budget}} s budget"

# What can run side by side. `lint-lisp` writes the compiled files that these Lisps read, so it comes first.
[parallel, private]
gate-parts: static-parts (part "test-core") (part "test-client") (part "test-e2e") test-parts

[parallel, private]
static-parts: (part "fmt-check") (part "typecheck") (part "lint-ts") (part "lint-sh")

[parallel, private]
test-parts: (part "test-broker") (part "test-mail") (part "test-program") (part "test-wakes") (part "test-human") (part "test-rally")

# Run one recipe and then show its output, so that those of several do not mix: all of it after a failure, else the end.
[private]
part name:
  @out=$(just {{name}} 2>&1); code=$?; \
    if ((code)); then echo "$out"; echo "== {{name}} FAILED after $SECONDS s"; \
    else tail -n 5 <<< "$out"; echo "== {{name}} passed in $SECONDS s"; fi; \
    exit $code

# the same, under the name `doctrine check commit` runs
alias check := gate

# the static checks: they change no files and need no database
[group('check')]
prove: lint-lisp static-parts

# run the broker's tests, starting the dev database if need be
[group('check')]
test: db-up compile test-parts

# Compile what has changed, so that the Lisps that run side by side only read the compiled files.
[private]
compile:
  @{{sbcl}} --eval '(asdf:load-system "postal-broker/tests")'

# the broker's tests that stay inside one Lisp
[group('check')]
test-broker: (test-suite "broker")

# the mailbox tests, which also stay inside one Lisp
[group('check')]
test-mail: (test-suite "mail")

# the tests of wakes over a database and sockets, the outbox included
[group('check')]
test-wakes: (test-suite "wakes")

# the tests that start the broker as a program
[group('check')]
test-program: (test-suite "program")

# the tests of the human's mailbox and the CLI's sockets, over a database
[group('check')]
test-human: (test-suite "human")

# the tests of rallies over a database: storage, reads and rules
[group('check')]
test-rally: (test-suite "rally")

[private]
test-suite name: db-up
  @eval "$(dev-db env)" && {{sbcl}} --eval '(asdf:load-system "postal-broker/tests")' \
    --eval '(postal-broker/tests:run-suites (list :{{name}}))'

# run single broker tests while working: just test-only NAME...
[group('dev')]
test-only +names:
  @dev-db up
  @eval "$(dev-db env)" && {{sbcl}} --eval '(asdf:load-system "postal-broker/tests")' \
    --eval '(postal-broker/tests:run-tests "{{replace(names, " ", '" "')}}")'

# run the pure core's tests in a Lisp of its own, without a database
[group('check')]
test-core:
  @{{sbcl}} --eval '(asdf:test-system "postal-broker/core")'

# Run the tests of the TypeScript client, the MCP server, the hook, the pi extension and the doctrine referee (RV-042 F-31:
# the referee's fixtures are checked in the gate). failglob: without a file, `node --test` would pass.
[group('check')]
test-client:
  @shopt -s failglob; node --test --test-timeout=20000 cli/*.test.ts client/*.test.ts mcp/*.test.ts hook/*.test.ts harness/pi/*.test.ts referee/*.test.ts

# They start brokers side by side, so compile first. Each wait in them has a limit of its own, and a test with several
# starts can take over 20 s on a busy machine, so the limit for a test is only there for one that hangs.
# Run the launcher's tests and the end-to-end tests. failglob: without a file, `node --test` would pass.
[group('check')]
test-e2e: db-up compile
  @eval "$(dev-db env)" && shopt -s failglob && node --test --test-timeout=60000 tests/*.test.ts

# Run only the rally end-to-end tests, without and with a stub referee. They are also part of test-e2e.
[group('check')]
test-rally-e2e: db-up compile
  @eval "$(dev-db env)" && node --test --test-timeout=60000 --test-name-pattern='^a rally (without a referee|with a stub referee)' tests/end-to-end.test.ts

# Prove the doctrine referee against the installed doctrine (RV-045 F-21, IMP-538): the fixtures are recordings, so a
# change in `doctrine show --json` shows here and not in the gate. Not part of the gate: it needs the host's doctrine
# and a ledger. Run it from the ledger's worktree: dir defaults to this one.
[group('check')]
check-doctrine-contract ref="RV-046" dir=justfile_directory():
  #!/usr/bin/env bash
  set -euo pipefail
  referee=$(nix build .#postal-referee-doctrine-rv --no-link --print-out-paths)/bin/postal-referee-doctrine-rv
  cd {{quote(dir)}}
  answer=$("$referee" {{quote(ref)}})
  echo "$answer"
  jq -e '(.turn | type == "string" or . == null) and (.over | type == "boolean")
    and (.parties | length == 2 and all(type == "string" and . != ""))' <<< "$answer" > /dev/null
  show=$(doctrine show --json -- {{quote(ref)}})
  jq -e --argjson answer "$answer" '.review as $r
    | $answer.parties == [$r.raiser, $r.responder]
    and $answer.over == ($r.awaiting == "none")
    and $answer.turn == (if $r.awaiting == "raiser" then $r.raiser elif $r.awaiting == "responder" then $r.responder else null end)' \
    <<< "$show" > /dev/null
  echo "the referee agrees with doctrine on {{ref}}"

# lint every language
[group('check')]
lint: lint-lisp lint-ts lint-sh

# recompile the broker from scratch; any warning, style warnings included, fails
[group('check')]
lint-lisp:
  @{{sbcl}} --load broker/scripts/lint.lisp

# eslint, zero warnings
[group('check')]
lint-ts:
  @npx eslint . --max-warnings 0

# shellcheck the sh scripts, zero warnings, and check the zsh files' syntax
[group('check')]
lint-sh:
  @shellcheck launcher/postal-run launcher/postal-launch
  @zsh -n shell/postal.zsh
  @zsh -n shell/_postal

# typecheck the TypeScript
[group('check')]
typecheck:
  @npx tsc --noEmit

# fail when `just fmt` would change a file
[group('check')]
fmt-check:
  @biome format .

# run a broker by hand on the dev database: just run /tmp/my-postal [DATABASE]
[group('dev')]
run directory database=DEV_DB_NAME:
  @dev-db up
  @eval "$(dev-db env)" && export PGDATABASE={{quote(database)}} POSTAL_RUNTIME_DIR={{quote(directory)}} && \
    exec sbcl --noinform --non-interactive --load broker/scripts/start.lisp

# -- database: a throwaway PostgreSQL for development and tests --

# start the dev database; idempotent
[group('db')]
db-up:
  @dev-db up

# stop it
[group('db')]
db-down:
  @dev-db down

# report where it is, or exit 1 when down
[group('db')]
db-status:
  @dev-db status

# throw the cluster away and start a fresh one
[group('db')]
db-reset:
  @dev-db reset

# open psql; arguments pass through: just db-psql -c 'select 1'
[group('db')]
[positional-arguments]
db-psql *args:
  @dev-db psql "$@"

# shell exports for your own tooling: eval "$(just db-env)"
[group('db')]
db-env:
  @dev-db env

# follow the server log
[group('db')]
[no-exit-message]
db-log:
  @dev-db log
