# A request names its conversation or says current; leaving it out is an error

Decided by the user, 2026-12-16, in the SL-003 design (inq-7). It answers half of RV-006 F-6, and replaces the sentence in brief v0.1 section 4
that counts a request with no conversation ID as the current conversation's.

- The field is `{"id": "..."}` or `{"current": true}`.
- Codex and pi send the ID. A missing one is a bug in the adapter, and the request fails visibly.
- Claude sends `current`, because its tool calls carry no conversation ID. Claude has one adapter and shows one conversation (EVD-021).

**Accepted limit.** A Claude sub-agent's call looks like the main session's, so it could change the role, refs or summary.
