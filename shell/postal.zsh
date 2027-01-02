# Harness functions that start each harness as a postal launch (postal SL-004).
# Sourced by the user's zsh setup. zmx-new and ZMX_NEW_RUNNER, an argv prefix
# word-split by zmx-new, are zmux's (zmux README). The Codex TUI runs with
# --no-daemon, and only the TUI: a leading flag would hide a subcommand from
# zmx-new, and only resume also needs a runner (zmux IMP-006).
claude() { ZMX_NEW_RUNNER='postal-run claude' zmx-new claude "$@" }
codex() {
  local -x ZMX_NEW_RUNNER=
  case ${1-} in
    '' | -* | resume)
      ZMX_NEW_RUNNER='postal-run codex'
      zmx-new codex --no-daemon "$@" ;;
    *) zmx-new codex "$@" ;;
  esac
}
pi() { ZMX_NEW_RUNNER='postal-run pi' zmx-new pi "$@" }
