# Project mail for zmux

Working brief · 14 December 2026 · Companion to zmux RFC-001

**This is the design record.** Release scope is in [brief-v0.1.md](brief-v0.1.md), and the target after it in
[brief-v0.2.md](brief-v0.2.md). Answers changed on 15 December 2026 carry a **Revised** note. Where this document disagrees with
a note or a release brief, the note or brief applies.

## Goal

Let Claude Code, Codex, pi and a human exchange durable text messages on one Linux host. Find the right correspondent by project, worktree, harness, presence, activity, task or role, then send directly. A sender can find out what happened even if the recipient was busy, disconnected or confined.

## Minimal v0.1 release proposal

**Revised.** Superseded by [brief-v0.1.md](brief-v0.1.md). Kept as history.

**Outcome.** From an existing zmux session, find the right supervised peer, ask a question and receive its reply without copying text between terminals. Claude Code, Codex and pi must each work in either role. Include real project jails and sandboxed Codex from the first integration test.

This is a proposed cut through the decisions below. The design record retains the wider intent. Deferred features need no placeholder implementations.

### First prove the round trip

1. Start two sessions through the usual wrappers. Register a stable launch identity and display name. Run list-agents, send, inbox, reply and ack through the actual harness tools. Use one thin client with a CLI for tests and humans. No peer lifecycle operations.
2. Use a broker stub first to establish endpoint access, distinct identities, end-hook correlation and how pending mail becomes visible. In particular, test Codex with the wrapper’s --no-daemon setting. The [zmux README](https://github.com/davidlee/zmux#readme) documents missing session context for hooks on the shared daemon. Test the MCP path separately from hooks.
3. Replace the stub with the durable broker. Prove a jailed Codex question reaches an idle peer and the reply reaches Codex. Repeat while busy. Verify an actual idle turn start on the request leg and classify the reply leg under Q23.

### Keep in the first durable implementation

- One broker, project-scoped Unix endpoints, PostgreSQL. Trusted launcher fixes authority and project. No database access from jails. Default to same-project discovery. Keep mutual links as explicit pairs if needed for first use.
- Distinguish display alias, launch instance, harness run and optional conversation ID. Address by resolved instance. On ambiguity leave pending and report why. Never substitute a reused name. Record route changes separately.
- One text body and one recipient per send. Separate message and delivery IDs even with one recipient. Reply by delivery ID. Atomically acknowledge and send back to the original sender. Allow standalone ack. Preserve parent links, quiet delivery and optional reply hint.
- Persist sender-scoped request IDs across transport retries. Reject reuse with changed payload. A lost response must not duplicate the message, charge or wake. Journal mailbox facts transactionally. Start independent instrumentation with a turn-ended observation even on mail-free turns.
- Implement the one-plus-replies budget, end-hook reset and single round trip. Show remaining credit and wake outcome. Use the inbox as recovery after missed hints. Keep every transaction short.
- Minimal directory fields include address, harness, worktree, last known availability and optional self-declared role, refs and summary. An idle or busy flag alone cannot establish whether a participant has retired.

### Candidate deferrals

Group delivery, richer search, elaborate footer formatting, limit increases, broad trace collection, reporting UI and worker channels. Keep their agreed semantics in the record. No generic selector language, queue framework or separate tracing service required.

### Remaining decisions and evidence

| Question | Proposed default | How to settle it |
|---|---|---|
| Can every idle harness answer an incoming request? | Required for all six pairings. Only the return wake may fall back to the next natural turn. | Run Q23 probes. |
| What closes a launch? | Explicit launcher close or confirmed host-side end. Disconnect means temporarily unavailable. | Probe terminal reuse, two live copies of a transcript and resume elsewhere. |
| Can each adapter reach the broker and correlate the end hook? | Use MCP where practical and a native adapter where necessary. | Run the wrapper and jail matrix before freezing the interface. |
| What must the sender see after failure? | Distinguish rejected, outcome unknown, delivered to mailbox and acknowledged. Report wake separately. Retry unknown outcomes with the same request ID. | Drop the response after commit and restart the broker. |
| Wire framing | One versioned, bounded request/reply protocol. | Check against the adapter spike. |

### Release gate

Exercise all six directed pairings. A finds B, sends a unique question, B retrieves it and replies by delivery ID, A retrieves the answer and acknowledges. Check one delivery each way, the parent link, both receipts and no third automatic turn. Exercise the reverse initiation separately.

Run failure cases once per relevant boundary. Restart the broker and WM with mail pending. Retry a committed send. Repeat an end hook. Reuse an alias. Reject an unlinked project. Confirm one sandboxed sender cannot change another participant’s presence. Confirm a stalled adapter holds no transaction. Record idle versus busy results per harness.

## Context and constraints

- zmux owns session lifecycle and supplies project and session labels. Its launcher already gives a jail limited access to host state through the zmx-state relay. Keep the mailbox separate so zmux can retain ADR-001.
- In ISS-006 a sandboxed hcom sender mistook invisible PIDs for dead peers and stopped the whole project. Sending must never change presence or membership. Window manager restarts must preserve mail.
- Agents commonly share a project jail and the host user's UID. Some workers run under tighter confinement. Grant messaging only. Exclude session control, terminal input, transcripts, executable configuration and direct database access. Treat peer text as untrusted.
- For idle direct requests apply Q23. Quiet messages wait for the next natural turn. Support a line-oriented CLI, Emacs and zp. Keep state outside checkouts and test with stub harnesses and isolated database state.

## Proposed direction

Run one host broker behind Unix domain sockets. The launcher supplies zmux metadata and the endpoint appropriate to the session. Keep administration on a host-only endpoint. The broker enforces scope and owns all mailbox writes.

Use one database on the existing PostgreSQL instance across projects. Scope identities, membership and deliveries by project. Concurrent writers, reporting and possible future memory queries justify using the existing service. No per-agent database roles or dependency on RLS. Verify that jails cannot reach the user's passwordless PostgreSQL login by another route.

Borrow mail's envelope, message IDs, reply references and per-recipient delivery records. Commit the message and resolved recipients together. Use LISTEN/NOTIFY as a wake hint and query outstanding deliveries on reconnect. Give trusted reporting clients read-only views. Human sends and acknowledgements follow the broker path.

Expose a small CLI and a stdio MCP adapter sharing the same client protocol. Use Common Lisp for the broker, Janet for the CLI and Rust via pgrx for the journal. Package with Nix. Memory and worker orchestration can wait.

## Design record

Append numbered questions below. Mark recommendations as proposed until agreed. Record the decision and its consequences under the same number.

### Q1 · What does “from Alice” guarantee? — Direction agreed

**Revised.** Each launch has its own socket, and the broker takes the sender from it. This is proof for a jailed sender only: unjailed processes share one user and can open any socket. An environment variable gives the socket's path, never the sender. There is no shared jail socket and no client ID from the environment. Humans use one host-only socket (DEC-001).

| Actor | Authority |
|---|---|
| Human | Sole ultimate authority. Sets policy and supervises orchestrators. |
| Unjailed orchestrator | Supervised, potentially in auto mode. May have broader project context. A peer of jailed orchestrators. |
| Jailed orchestrator | Default supervised session with write access to the worktree root. May direct workers. |
| Worker · target v0.2 | Unsupervised, additionally confined, possibly worktree-bound with restricted Git access. Can reply only on the channel its orchestrator supplies. No discovery, shared mailbox or channel creation. |

**v0.1.** Share a socket within a project jail. The broker takes authority class and permitted origin projects from trusted endpoint configuration. The MCP adapter obtains clientID from the ZMX-derived launch environment and supplies it implicitly. Omit sender and acting mailbox overrides from model-facing tools. Reject missing or inconsistent bindings and check that an acknowledgement belongs to the acting participant. Human inspection leaves receipts untouched.

This prevents accidental mix-ups. Peers sharing an endpoint can deliberately claim one another's IDs. Within an authorised project, addressing routes attention. Strict confidentiality is out of scope. Keep secrets, API keys and PII out of messages.

**Boundary to verify.** A host socket reachable by an unjailed agent under the human's UID cannot by itself prove human authorship. Keep policy changes outside agent tools. Never treat a human label in a message as privileged approval.

**v0.2.** Introduce isolated sockets with worker support. Bind each worker endpoint to one existing exchange and exclude the parent's mailbox endpoint.

### Q2 · How does mail follow a specific agent? — Precedence decided

**Revised.** Mail stays with the launch it was addressed to. There is no fallback to another launch with the same conversation, even after retirement (DEC-001).

Claude and Codex wrappers normally create a fresh ZMX session. A conversation can resume elsewhere or run in two sessions concurrently. The addressed ZMX session retains priority through temporary disconnections. Only after confirmed retirement may another session running the same conversation receive its mail.

**Proposed mechanics.** Capture the original session instance and, when known, its harness and conversation ID. A reused name cannot inherit mail. Keep one logical delivery. Record a route change separately, preserving the original address and the actual run that acknowledged it. Replies retain the original target and fallback. Apply authority checks to any replacement.

Treat a busy session as available. Require confirmed closure before automatic fallback. If the conversation ID is missing or multiple replacements qualify, leave mail pending and expose the reason. Never guess from a role or a similar transcript.

**Lifecycle proposal.** Auto-register on first connection against a trusted launch binding. Reuse ZMX turn-hook state for availability. A host-side PID check can inform reconciliation. A missing process in a caller's namespace or an adapter disconnect cannot retire a mailbox.

### Q3 · What can a delivery receipt promise? — Decided

An adapter submits a body to a harness and crashes before recording success. Retrying can repeat the instruction. Suppressing the retry can lose it.

| Approach | Consequence |
|---|---|
| Push the body | Saves a tool call. Recovery may present it twice. |
| Wake and fetch, clear on fetch | Cheap, but a lost tool response can clear unseen mail. |
| Wake and fetch, clear on acknowledgement | Adds a tool call for standalone acknowledgements. Recovery can safely list outstanding mail again. |

**C · Wake, fetch, acknowledge.** Commit a send once per sender and request ID, with one delivery per resolved recipient. Report delivery to the mailbox at commit. Wake with a coalescible hint. Fetching is repeatable and leaves mail pending. The agent acknowledges one or more deliveries explicitly. A reply to a specific delivery also counts as acknowledgement. Duplicate acknowledgements are harmless. Acknowledgement says nothing about task completion.

Only new arrivals trigger ordinary wakes. Reconcile pending mail on reconnect or the next turn. Unacknowledged mail alone must never keep an agent running. Record sends, deliveries, wake attempts, retrievals and acknowledgements as events. The two receipt milestones are delivered and acknowledged.

Where supported, record which deliveries entered a particular turn’s context and how far that turn progressed, including completion. Correlate by turn ID and delivery IDs. A completed turn alone proves nothing about which messages it included. Even confirmed inclusion followed by completion leaves mail pending until the agent acknowledges it. Missing evidence means unknown.

### Q4 · Does permission to initiate imply permission to reply? — Decided for v0.1

**Revised.** Project links move to v0.2. v0.1 covers one project.

**Yes.** Mutual links allow jailed and unjailed orchestrators in linked projects to discover and message one another. No current use case warrants directed grants. Revisit scoped replies for workers in v0.2 independently of project links.

**Proposed details.** Default to the local project. Permit explicit selection of a linked project or all authorised projects. A link grants discovery and direct messaging only. It grants no access to the other project's archive. Links never compose transitively. Recheck policy on every send, including replies. Revocation leaves accepted deliveries intact.

### Q5 · Which facts should be recoverable from events? — B preferred, journal proposed

**Revised.** The journal moves to v0.2. v0.1 uses option B's relational facts alone. This also applies to Q6 and Q25 to Q29.

| Option | Source of truth | Consequence |
|---|---|---|
| A · Audit log | Current mailbox rows | Simple reads. Rebuilding state from events carries no guarantee. |
| B · Immutable mail and receipt facts | Stored messages, resolved deliveries and acknowledgement events | Derive pending mail with a view. Harness observations can evolve independently. |
| C · Full event sourcing | Ordered event streams for all state, including membership and routing | Rebuild any projection. Requires replay rules and versioning across the domain. |

**Proposed B.** An immutable message records the send. Each delivery records one resolved recipient. Persist both atomically. A unique acknowledgement per delivery closes it. Derive pending mail directly from the relational facts. A reply that acknowledges a delivery commits both facts together.

Replay never re-resolves historical audiences or triggers live wakes. A late observation can enrich the timeline without reopening mail. Test by rebuilding the inbox after discarding every harness observation. The pending set must be identical.

**Transactional journal.** Append a versioned event for each new mailbox fact in the same Postgres transaction. A failed append rolls back the send or acknowledgement. An idempotent retry adds no second event. Keep the relational rows authoritative for mailbox operations. Include stable IDs and resolved recipients in the journal so consumers can reconstruct delivery history without consulting current policy. Include the complete immutable message in MessageSent (Q28).

Harness instrumentation has independent value. Allow observations with no message attached. Record source, session, optional turn and trace IDs, event kind and version, source time and broker recording time. Carry source event IDs for retry deduplication. Keep raw prompts, transcripts and tool output out by default. A shared journal confers no global read access on agents.

### Q6 · What does global journal ordering guarantee? — Decided

A trace groups related work across sessions. A journal position orders accepted events across traces. Late observations keep their original timestamps and append at the current position.

| Choice | Guarantee | Cost |
|---|---|---|
| A · Unified timeline | Search and correlate events across projects | A timestamp or sequence alone cannot safely checkpoint a live consumer |
| B · Global append position | Resume after N without missing a later commit below N | All appends briefly contend on one transactional counter |
| C · Separate positions per source | Independent writers and replay within each source | Consumers track several cursors and merge histories |

**B · Global append position.** After domain work, increment a shared counter row by the batch size, append the batch in that range and commit immediately. Keep external calls outside the transaction. Use notifications to wake readers. Test concurrent commits, rollback, reconnection and a late turn observation. If trace traffic delays mail, revisit sequencing or batch trace ingestion.

**Invariant.** No transaction waits on an agent, harness or client socket. Read and validate the complete bounded request before BEGIN. Resolve recipients and write domain facts, allocate positions last, append events and commit before replying or attempting a wake. Record later observations and acknowledgements in fresh transactions. A watch waits outside any transaction.

**Failure test.** Stall a sender halfway through a request, block a wake adapter indefinitely and stop a client reading its response. In each case verify the stalled operation holds no open transaction and another project can append and checkpoint.

### Q7 · How much of the trace service ships with mail? — Decided

**Revised.** Harness observations move to v0.2.

| Scope | v0.1 surface |
|---|---|
| Mail only | Internal journal and messaging observations |
| Mail plus harness observations | Same daemon, separate bounded batch input for session, turn and tool events independent of mail |
| General event service | Independent producer registration, subscriptions and replay API |

**B · Mail plus independent harness observations in v0.1.** Let a harness report a turn with no mail involved. Derive its scope from the endpoint. Reserve authoritative mailbox events for the broker. Start with trusted SQL readers. Defer a public replay protocol until a consumer needs it.

### Q8 · Who chooses the recipient? — Decided

**Revised.** A send may carry guards on the recipient's declarations, and bounces if one fails (DEC-001). Guards are in v0.2. v0.1 includes quiet group and broadcast sends.

The sender does. The usual case is finding the SL-049 lead orchestrator to discuss a phase 7 dependency. Search broadly with list-agents, inspect the matches, then send to one stable address. Discovery never wakes anyone. Ambiguity stays with the sender. Never silently expand a stale address into a fresh search. Group and broadcast sends require explicit intent. Defer competing consumers.

**Wake budget.** Aim to start at most one recipient turn per ordinary send. Coalesce arrivals for an idle recipient. Queue for a busy one. A failed or uncertain wake never justifies trying another matching agent. Keep Q2 conversation fallback distinct from reselection.

### Q9 · What does an agent advertise? — Open vocabulary agreed

**Revised.** Declarations have two layers. Launch facts persist for the launch. Conversation claims, including role, task, refs and summary, are cleared when the conversation switches (DEC-001).

Use the same activity report for human orientation at turn end and agent discovery. Register available fields at boot, fill gaps as the assignment becomes known and update on change.

| Source | Fields |
|---|---|
| Launcher and harness | Project, worktree, ZMX session, harness, model, permission mode, confinement |
| Instructions and agent updates | Working role, active task, transient subtask |
| Hooks | Turn state, last update, end-of-turn display |

Permission mode and confinement are independent. A jailed agent may run with approvals disabled. A working role such as researcher grants no authority. Keep broker-established scope separate from all advertised attributes.

**Decision.** Activity has an open vocabulary. Project skills can suggest terms. The broker never interprets a label such as handed-over as an instruction to change assignment or routing.

Keep an assignment across turns with role, task references and title. Add a turn update with optional subtask references, activity and a short summary. Treat references as opaque project-local strings. The agent supplies meaning. The tool publishes the update. The hook renders the footer. If publication fails, still print locally.

Example footer — `[SL-030 / RV-156: handed over — pi ×2 then cold Codex (Sol) pass]`

Retain each field until explicitly changed or cleared. Show observed harness state separately from the last declaration. A handover does not automatically clear an assignment.

### Q10 · Does reference order imply responsibility? — Decided

**Revised.** Refs are conversation claims, cleared when the conversation switches (DEC-001).

Use ordered, deduplicated `refs` arrays on assignment and turn status. By convention, put the main reference first. Preserve order for display. All references match in discovery. Position alone never determines ownership, ranking or routing.

Example — assignment `refs = ["SL-049"]`, status `refs = ["RV-156", "SL-116"]`. Render as `[SL-049 / RV-156 + SL-116: checking phase 7 dependency]`. Replacing the status references leaves the assignment references intact.

### Q11 · How does one update reach both the terminal and the directory? — Decided

**Revised.** Omitted fields keep their value only within a conversation (DEC-001). The footer uses zmux's labels and window title, not hook output (RV-001 F-7).

Expose one MCP tool, `self-identify`. Every declarable field is optional. Merge supplied fields into the current registration immediately. Omitted fields keep their last value across turns. The tool cannot change the caller’s identity or authority.

Typical call — `self-identify({"summary":"pending your answer to question 7"})`

The end-of-turn hook always prints, even without a call. Show all populated fields on the first turn. Thereafter use a configurable format, for example refs, status, activity and summary. Highlight changed values. Rendering never refreshes the declaration.

**Proposed details.** Compare final values with the start-of-turn snapshot so multiple updates produce one net diff. Replace supplied arrays as a unit. Use `[]` to clear references and `null` to clear a scalar. Indicate cleared fields once. Record declarations with turn IDs so a reaffirmation is observable without highlighting an unchanged value.

### Q12 · Who sees possible drift? — Both, v0.2+

An optional read-only project check can flag inconsistent declarations to the human in the footer and to the agent at its next natural turn. Remind the agent only when a discrepancy appears or changes. Show the evidence without rewriting declarations, blocking display or triggering a turn. Keep Doctrine knowledge in the adapter.

### Q13 · How far back can discovery look? — Historical search deferred to v0.2+

For v0.1 search current registrations. Preserve timestamped declaration events, including changed fields and explicit clears, linked to the participant and run. A footer render adds no evidence of recent activity.

Later, support fuzzy activity search weighted by recency. Show the matching past activity and its date alongside the current assignment. Apply current visibility policy before ranking. A historical match helps the sender identify a correspondent and never becomes a routing rule.

### Q14 · Which mail should start a turn? — Decided

Enforce at most one wake target per message. Direct mail requests a best-effort wake by default and may be quiet. Group and broadcast mail always wait for a natural turn, even if only one agent matches. Reject an explicit multi-wake request. All modes use the same durability and acknowledgement rules.

### Q15 · How much can an agent send? — Direction agreed

**Revised.** v0.1 uses a fixed cap: three sends per turn by default, with the first reply to each delivery free. Reply credits are in v0.2.

One free reply per received message plus one discretionary send per turn. This replaces the three-message cap. Request any increase before the first send of the turn. Grants expire at turn end.

**Proposed accounting.** Each delivery carries one non-transferable reply credit valid only for a reply to its sender. It survives turn boundaries until spent. A further reply consumes the discretionary send, as does a new message. Standalone acknowledgements and status reports cost nothing. Charge atomically on acceptance. Retries never double-charge. A reply credit does not confer wake permission.

### Q16 · What stops a one-message reply loop? — Decided for v0.1

**Revised.** In v0.1 the first reply to a delivery wakes, unless that delivery was itself a reply.

Allow one automatic round trip per direct request. A can wake B by direct message. B’s mail-triggered turn may wake A once by replying to the triggering delivery. A return alone grants no further wake. Independent requests in the same batch retain their own allowances (Q17). A fresh discretionary send is a separate request (Q19). Standalone acknowledgements never wake.

Apply the send budget independently. When wake eligibility runs out, deliver quietly and report the suppression to the sender and journal. Consume the return allowance atomically with the eligible reply.

**Rally exception (SL-008).** Q16 stays for ordinary mail, and for mail sent while a rally is still binding its roles. Between the two parties of an open rally, the turn decides who is woken, not the message type: such mail never wakes by itself, and the broker's turn notice wakes the new holder. In a rally without a referee, the message that passes the turn is not counted against the send cap and not refused by it. Every other rally message counts as usual.

### Q17 · What if one wake covers several requests? — Decided

**Revised.** v0.1 has no return-wake allowance. Q16's revised rule applies to each delivery.

One return wake per initiating turn and recipient pair. If A and C both ask idle B a question, wake B once. B can wake each requester once through separate direct replies. Multiple requests from the same turn at A to B share one allowance.

Record eligible deliveries with the wake batch. Derive the return target from the referenced delivery. Neither quiet mail nor a return message gains wake rights through batching. The ordinary send limit still applies.

### Q18 · What starts a fresh budget? — Decided

**Revised.** The budget resets at turn start, because an interrupted turn may report no end (CON-001).

Assume every harness supplies an end-of-turn hook. Start with one discretionary send. Each distinct end hook resets it to one without accumulation. A reconnect or tool call changes nothing. No start hook or native turn ID required. Deduplicate retried end events using an adapter event ID.

### Q19 · Can the extra send wake a third agent? — Decided for v0.1

Yes. Any turn can spend its discretionary send on a fresh direct request with normal wake eligibility. Accept the risk of chains of independent requests. No turn-origin detection or suppression marker. Q16 still limits return wakes on replies.

### Q20 · How does an agent request a higher send limit? — Decided

**Revised.** Moves to v0.2. In v0.1 the launcher sets the cap.

Before the first send of a turn, request a total discretionary allowance and give a reason. Automatically grant requests within the configurable ceiling (default three total). Reject larger requests. Grants never stack and expire at turn end. Journal the request and outcome and show any increase in the footer. Reply credits and wake rules are unchanged.

### Q21 · Should a sender indicate whether it wants an answer? — Decided

**Revised.** Moves to v0.2.

Show an optional reply hint in the inbox. Values are `requested`, `unnecessary` or omitted. A quiet question may need an answer later. An urgent correction may warrant waking a peer without inviting a response. The hint changes neither acknowledgement, reply credits nor wake policy. No reminders or resolution tracking.

### Q22 · Who sees replies to a group message? — Decided

Direct replies only. A thread reference links messages for navigation and grants no extra visibility. If the group needs the conclusion, send a fresh summary to the group.

### Q23 · Minimum wake behaviour — Decided for v0.1

**Revised.** All three harnesses can be woken when idle (EVD-001, EVD-002, EVD-007), so v0.1 requires grade A. Codex after Esc is an accepted exception.

For each directed pairing, start with a live idle recipient. Have the requester send a wake-enabled question and become idle before the reply. Record both legs separately.

- **A · Target.** Recipient wakes and answers. Requester wakes and uses the answer without human input.
- **B · Acceptable only if A is unavailable.** Recipient wakes and answers. Requester sees the pending reply automatically at its next natural turn.
- **Fail.** The idle recipient needs prompting or manual polling. B in one direction cannot excuse a failed request in the reverse direction.

First test a fixed inbox hint and observe a fresh turn in the intended launch. Keep peer text in the mailbox. Command success alone is insufficient. Check for duplicate turns, wrong-session delivery and interruption of busy peers.

**Candidate mechanisms for the locally owned spike, pending verification**

1. [Codex queue](https://developers.openai.com/codex/cli/reference/) by thread UUID against the existing jailed --no-daemon wrapper. Verify both idle start and hook identity. Avoid --resume during this probe so a second launch cannot mask failure.
2. [Claude Code custom channel](https://code.claude.com/docs/en/channels-reference) via a local stdio MCP server. Verify account enablement, development channel loading and idle turn start.
3. [pi extension](https://docs.pi.dev/latest/extensions) using sendMessage with triggerTurn while idle. Confirm the extension distinguishes the custom event and handles busy arrivals without steering.

### Q24 · Which language for the broker? — Decided

**Revised.** The CLI and adapters use TypeScript, not Janet. Rust arrives with the journal in v0.2.

The main distinction is who owns the long-lived harness connections. If harness-side adapters own them, the broker mostly executes short PostgreSQL transactions and signals subscribers. If the broker manages adapter processes, it also owns their restart, isolation and backoff policies.

| Candidate | Best reason to choose it here | Trade-off |
|---|---|---|
| Rust | Share protocol types and client code across daemon, CLI and stdio MCP. Familiar deployment and testing path. | Explicit supervision and cancellation for long-lived tasks. |
| Elixir | Supervise independently failing adapters and subscriptions if those live inside the service. | A separate lightweight jail client may still be desirable. |
| Common Lisp | Inspect live state and experiment with routing and trace analysis. | Need a repeatable path from interactive changes to tested restart behaviour. |
| Zig | Keep a small native client and align with zmx implementation experience. | More ownership of resource lifetimes and failure paths in the daemon. |

**Decision.** Common Lisp (SBCL) owns the broker, mailbox policy and transactions. Janet provides the CLI over the public Unix socket. Rust supplies a reusable PostgreSQL journal extension via pgrx. Nix packages the components and tests them together. Harness adapters can use their native runtimes.

### Q25 · Who commits a send? — Decided

A reply can create a message and delivery, acknowledge its parent, consume credits and append journal entries. One PostgreSQL transaction must own the entire change. A separate append RPC after a Lisp database commit would break that invariant.

| Option | Transaction owner | Consequence |
|---|---|---|
| Rust command service | Rust receives one complete operation and commits facts and events | Preserves a reusable journal crate behind a mailbox-specific command layer. Adds a private protocol. |
| Lisp with SQL append function | Lisp writes facts and calls the journal function on the same connection | One daemon. Rust can supply readers, verification and replay tooling if needed. |
| Lisp with Rust library | Rust owns the transaction behind a single in-process command call | Same command contract as the service, with an FFI boundary and shared failure domain. |
| **Lisp with pgrx extension · chosen** | Lisp calls a Rust-backed SQL function within its own transaction | Reusable across languages. Package and test against the deployed PostgreSQL major version. |

**Commit path.** On one connection, check request identity and current preconditions, write mailbox facts and charge credits, then append one ordered event batch through the extension. Commit before returning success or attempting a wake. Propagate append errors to abort the whole operation. Retry an uncertain commit with the same request ID.

Keep session, delivery, authority and budget semantics in Lisp and mailbox constraints. The extension owns generic append and position allocation. No separate Rust daemon. Nix pins PostgreSQL, pgrx and its build tooling. Test installation in a disposable cluster, rollback after append, concurrent ordering, lost responses and two attempts to spend the last credit.

References — [pgrx](https://github.com/pgcentralfoundation/pgrx) · [PostgreSQL SPI](https://www.postgresql.org/docs/current/spi.html)

### Q26 · What is the journal ordering boundary? — Decided

One journal across all applications, projects, harnesses and event types. All producers append in the same PostgreSQL database using one transactional counter. The append API takes no journal name. Each consumer maintains its own checkpoint in the global order. Consumers filter by metadata subject to access policy.

**Named streams are required.** The journal orders every append. A stream identifies a logical history within that journal. Support reads across the journal and reads by stream name in the same relative order. Stream names remain application-defined. A global reader can follow every stream with one checkpoint.

**Stream membership decided.** Each event belongs to exactly one canonical named stream. Record secondary relationships in metadata. For example, an acknowledgement in a message stream can reference the recipient session and turn without appending a second copy to the session stream.

### Q27 · Should named streams have revisions? — Decided

Assign each event a global journal position and a consecutive revision within its canonical stream, starting at 1. Check the optional expected revision once against the stream head before appending the batch.

| Expected revision | Condition |
|---|---|
| Omitted | Unconditional append |
| 0 | Stream must be new |
| Positive n | Current revision must equal n |

A mismatch rejects the entire batch. Concurrent writers expecting the same revision cannot both commit. Test two writers racing to create the same stream, then retry with a stale revision. Verify that rejected appends leave the stream unchanged.

### Q28 · What must an event preserve independently? — Decided

**B · Snapshot.** Each MessageSent event contains the complete immutable message, including its body, sender, original address, message ID, optional parent ID, delivery preferences and reply hint. Record resolved recipient IDs in the same journal batch. Delivery and acknowledgement events reference IDs without repeating the body.

Journal readers can reconstruct conversations without access to mailbox tables. This duplicates content across the two stores. Journal access and retention must account for that copy.

**Acceptance test.** Replay a question, its reply and both receipts with mailbox tables inaccessible. Recover both bodies, the reply link, actual recipients and acknowledgement state once each, including after a retried send.

### Q29 · How should appends across streams compose? — Decided

If each message owns a stream, replying can acknowledge the parent in one stream and create the reply in another. A dedicated multi-stream API could validate all heads in one call. Alternatively, compose single-stream calls inside the existing PostgreSQL transaction.

**Decision.** Expose only single-stream batch append. Finish domain work before appending. Issue the appends consecutively on the same connection and propagate any conflict to roll back the entire command. Acquire the global counter lock before stream locks consistently across writers. Test a conflict on the second append. Neither stream, mailbox rows nor credits may change.

### Q30 · What happens to direct mail while the recipient is disconnected? — Decided

**Revised.** There is no successor after retirement. New sends are rejected and pending mail is stranded (DEC-001).

Queue by default for a known disconnected launch. Exclude it from default live discovery. Report durable acceptance and wake unavailability separately. Reconcile pending deliveries on reconnect. A socket disconnect alone never retires a launch or transfers mail.

After confirmed retirement apply Q2. Without a unique authorised successor, reject new sends and show existing pending deliveries as stranded. Never transfer by alias alone.

### Q31 · Should reconnection wake an idle recipient? — Decided

Coalesce previously unattempted eligible wake requests into one hint on reconnect. Quiet and already-attempted deliveries remain visible without triggering a fresh turn. Test repeated reconnects and a broker restart between dispatch and confirmation.
