# A wake stays waiting until a Codex session has reported a conversation

Decided by the user, 2026-12-16, in the SL-003 design (inq-8). To be built in step 5.

Codex can be woken only by conversation ID, and postal learns the ID at the first prompt (EVD-023, EVD-028). Until then a wake for that
launch stays `waiting` and uses up no attempts. The first prompt then shows the mail. The sender may see `waiting` for a long time.
