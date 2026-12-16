# CHR-008: Check whether pi's extension can put its conversation ID on a tool call

From step 4 of the build order, a request that depends on the conversation names it, or says `current` (DEC-008). DEC-008 says that pi sends
the ID. Nobody has tested that pi's extension knows the ID when one of its tools is called (SL-003 design, section 6).

**Try:** an extension with a tool that reports the conversation ID it sees. Call it in a new session, and after each way that pi has to switch, fork or
resume. The ID must be that of the conversation that made the call.

**Then:** record the result as evidence, and in `docs/harness-capabilities.md`. If it does not work, DEC-008 needs another look before step 4's
design builds on it. Sending `current`, as Claude does, is the obvious alternative.
