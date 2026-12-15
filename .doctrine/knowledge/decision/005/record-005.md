# A launch is one zmx session instance, even when its shell runs several harnesses in turn

Decided by the user, 2026-12-16, in the SL-003 design (inq-2).

Some zmx sessions hold a shell. The user can run Claude there, quit it, and start Codex. Both runs are the same launch: one ID, one
socket, one mailbox.

- Starting another harness registers the launch again. That updates its harness and confinement, and clears its current conversation.
- Mail still pending for the first harness is seen by the next one. The user accepted this.

DEC-001 (address by launch) is unchanged. Brief v0.1 sections 3 and 4 say that harness and confinement last for the launch, and need
this correction.
