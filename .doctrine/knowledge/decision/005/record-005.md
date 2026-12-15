# A launch is one zmx session instance, even when its shell runs several harnesses in turn

Decided by the user, 2026-12-16, in the SL-003 design (inq-2).

Some zmx sessions hold a shell. The user can run Claude there, quit it, and start Codex. Both runs are the same launch: one ID, one
socket, one mailbox.

- Starting another harness registers the launch again. That updates its project, worktree, harness and confinement, and
  clears its current conversation. Only the name and launch ID stay.
- Mail still pending for the first harness is seen by the next one. The user accepted this. If the shell has moved to another project, that
  mail can come from the old one.

**Project and worktree added 2026-12-16** (user, inq-12). A shell can change directory between harnesses: zmux.4 has the label
`project=zmux`, but its working directory is in orrery. Keeping the first project and worktree would list the agent in the wrong project.

DEC-001 (address by launch) is unchanged, except that these launch facts can now change. Brief v0.1 section 4 says that they last for the
launch, and needs this correction.
