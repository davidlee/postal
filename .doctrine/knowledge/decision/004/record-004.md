# DEC-004: Conversation ID on messages; the broker chooses the adapter

Decided by the user, 2026-12-15, in the SL-002 design (inq-7). For the step 3 socket protocol.

**Confirmed by the SL-002 trials.** The user accepted the resulting rules on 2026-12-16 (`docs/brief-v0.1.md` §4): a wake may use any live
adapter, and claims are judged by the conversation ID they carry, not by which adapter is newest.

The conversation ID is a claim by the adapter. The launch is still identified only by its socket (DEC-001).
