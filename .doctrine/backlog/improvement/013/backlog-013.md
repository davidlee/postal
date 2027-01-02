# IMP-013: Warn on registration failure and support codex resume recovery

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Plain codex once opened without messaging. Fresh launch worked. Cause unknown.
The shell function bypasses registration for resume. Explicitly routing resume
through the interactive runner restored messaging.

## Sketch

Route codex resume through the same branch as plain codex. Preserve one-shot commands.
For an actual registration failure, display the existing reason once, include
recovery guidance and wait three seconds before continuing. Preserve DEC-013
silent declines, which also exit 1. Give Codex MCP users a missing-socket error
that tells them to exit and run codex resume with their thread ID.

Check success, decline and failure timing, resume argv and one-shot bypass,
and disconnected MCP output. Replaces SL-009.
