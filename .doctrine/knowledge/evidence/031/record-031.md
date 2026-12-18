**Question.** CHR-008: does pi's extension know the conversation ID when one of its tools is called (DEC-008)?

**Answer.** Yes. Read from the docs and source, 2026-12-18. Not run.

**Sources.**

- Installed pi 1.10.0 (`libexec/pi/docs/extensions.md` in its Nix store path):
  - Tool `execute(toolCallId, params, signal, onUpdate, ctx)` receives `ExtensionToolContext`, which extends `ExtensionContext`.
  - `ctx.sessionManager` offers `getSessionId()`. The docs' own example puts it on a request header.
  - `/new`, `/resume`, `/fork` and `/clone` emit `session_shutdown` for the old extension instance, then `session_start` for a new one.
  - "Captured old `pi` / old command `ctx` session-bound objects are stale after replacement and will throw if used."
- The 1.10.0 binary contains the stale-context error text, so the check is built in.
- Source in `~/.local/src/pi` (v1.4.0-22, an older line than the installed one, so supporting only):
  - `runner.ts`: the `sessionManager` getter calls `assertActive()`, which throws once the runtime is invalidated.
  - `agent-session-runtime.ts`: `teardownCurrent()` aborts the active run, which persists its tool results to the old session, before it disposes the session.
  - A non-persisted fork changes the ID of the same `SessionManager` object in place. A `SessionManager` captured from an old ctx would then report the new ID.

**Consequences for the adapter.**

- Read `ctx.sessionManager.getSessionId()` from the `ctx` of each tool call. Do not keep a `SessionManager` across calls.
- A call that outlives its session gets an error from the stale ctx, not another conversation's ID. That is the loud failure that DEC-008 asks for.
- `/tree` moves within one session and keeps its ID. Postal sees no conversation switch there, and pi reports none (EVD-015 covers only `/new`, `/resume` and `/fork`).

**Not shown.** Nothing was run. EVD-015 already showed the new session ID reaching `session_start` after each switch in the jail.

**Supports:** DEC-008 as written for pi. Closes CHR-008.
