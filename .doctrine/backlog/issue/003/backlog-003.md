# ISS-003: Codex's automatic review can deny postal_reply, and the asker is not told

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Found in SL-006 PHASE-15 (2026-12-22, codex-cli 0.177.3, postal 7c92950), in an unjailed Codex (gpt-6-luna, low) with `approvals_reviewer = "auto_review"` in `config.toml`.

A peer asked for the working directory and the model. The woken Codex called `postal_reply`, and Codex's review denied it: it would disclose a non-public path to another agent. For the second such question, 40 s later, the
agent acknowledged both messages and did not try to reply, because of the first denial. Neither asker got an answer, and nothing told them why.

The review is not consistent: about 40 minutes earlier an unjailed Codex (gpt-6.2-sol, medium) answered the same question twice. The jailed Codex runs without approvals, so it does not meet this.

**Effect:** an unjailed Codex can be woken and read its mail, and still leave a peer without an answer.

**Ideas, for the user to decide:** an approval setting for `postal_reply` in Codex's entry for postal, which would loosen a check on what the host tells a jailed agent (RSK-001); words in the tool's description that ask for
a short reply such as "I cannot answer that"; or accept it and document it.

**Accepted by the user, 2026-12-22:** a jailed Codex has no such review, and in an unjailed one the user is present and can approve the reply. No change of the approvals; documented in `docs/install.md`, "Wakes and the send cap".
