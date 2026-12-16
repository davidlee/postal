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
  @just prove test-core test && t=$SECONDS && \
    echo "gate: $t s, $( ((t > {{gate-budget}})) && echo OVER || echo within) its {{gate-budget}} s budget"

# the same, under the name `doctrine check commit` runs
alias check := gate

# the static checks: they change no files and need no database
[group('check')]
prove: fmt-check typecheck lint

# run the broker's tests, starting the dev database if need be
[group('check')]
test:
  @dev-db up
  @eval "$(dev-db env)" && {{sbcl}} --eval '(asdf:test-system "postal-broker")'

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

# lint both languages
[group('check')]
lint: lint-lisp lint-ts

# recompile the broker from scratch; any warning, style warnings included, fails
[group('check')]
lint-lisp:
  @{{sbcl}} --load broker/scripts/lint.lisp

# eslint, zero warnings
[group('check')]
lint-ts:
  @npx eslint . --max-warnings 0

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
