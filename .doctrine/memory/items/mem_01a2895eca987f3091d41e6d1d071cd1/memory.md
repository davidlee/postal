Observed in SL-004 PHASE-08 (2026-12-19) on the real broker.

zmx-new cannot nest: inside an existing zmx session it `exec`s the (runner-wrapped) command in place
(`zmx-new.sh`, "Inside a session it runs in place of this script"). The session's process is then the
shell the user typed in, not the harness (unjailed) or the outer bwrap (jailed). postal-launch registers
under that session process, so:

- the launch stays live after the harness exits, and is retired only when the shell exits;
- restarting the harness in the same shell re-registers under the same launch ID with a new `run`.

SL-004 design §1's lifetime invariant ("the session's process ends when the harness does", C-54) holds only
for starts that open their own session (run `claude`/`jcl`/… from a terminal outside zmx). For checks by
hand, start each harness outside zmx.
