# Postal v0.2 · Target specification

15 December 2026 · Local Linux deployment · Q numbers refer to [brief-full.md](brief-full.md).

This was the v0.1 brief until 15 December 2026. It is now the target after [v0.1](brief-v0.1.md), which is the only source for
v0.1 scope. It includes the changes made by DEC-001 (address by launch) and CON-001 (end-of-turn events are not guaranteed).
Where v0.1 is more precise about identity, retries, wakes and lifecycles, v0.1 applies. Each addition to it needs a consumer before it is built. Acceptance criteria describe work to verify.

**Added to v0.1:** the journal and its pgrx extension, harness observations, reply credits and allowance requests, mutual
project links, guarded sends, reply hints, and separate assignment and activity declarations.

## 1. Release contract

A supervised Claude Code, Codex or pi session can find a specific peer, ask a question and receive a reply across the existing zmux confinement boundary. The human never copies text between terminals.

Repeat v0.1's six directed pairings against this release. Hold the answer until the requester is idle. Grade each direction independently.

| Initiator | Recipient | Required evidence |
|---|---|---|
| Claude | Codex | A or documented B |
| Claude | pi | A or documented B |
| Codex | Claude | A or documented B |
| Codex | pi | A or documented B |
| pi | Claude | A or documented B |
| pi | Codex | A or documented B |

**A is the target.** An idle recipient wakes, fetches and replies. The requester wakes and uses the answer. **B is acceptable only where A proves unavailable.** The recipient still wakes and answers. The requester automatically sees the pending reply at its next natural turn. Manual polling or prompting the recipient fails either grade. Record the observed harness versions, launcher flags, confinement, turn evidence and reason for each B. A successful wake command alone proves nothing. (Q23)

## 2. Components and trust · Q1, Q4, Q24–25

| Owner | Responsibilities |
|---|---|
| zmux and trusted launcher | Session creation and closure, launch metadata, project and endpoint binding |
| Common Lisp / SBCL user daemon | Unix socket API, directory, routing, budgets, transactions, wake coordination |
| TypeScript CLI | Line-oriented human and script access to the same API |
| Harness adapters (TypeScript) | Tools, fixed inbox hints, hook events and footer |
| PostgreSQL with Rust/pgrx | Relational mailbox and reusable journal extension |
| Nix | Packages, migrations, user service configuration and disposable test environment |

Keep the broker outside zmux. Use one local database across projects, outside checkouts. Trusted reporting clients may read views. Route all application mutations through the broker. No network service, cloud account or model key is needed for the mailbox.

The journal extension needs a NixOS system configuration change, a superuser to run `CREATE EXTENSION`, and a pgrx release that supports the host's PostgreSQL 18 (not yet checked). Nix pins PostgreSQL only for the test cluster. The production server is a system service with its own upgrade cycle.

Give each launch its own socket, bound into that launch's jail only. The broker takes the sender from the socket, which bounds authority and permissible origins (DEC-001). For unjailed sessions this prevents mix-ups, not impersonation, as in v0.1. Take no client ID from the environment. Omit sender overrides from model tools. Reject acknowledgements for another launch's deliveries. Humans use one host-only socket, and administration uses another. Neither is ever bound into a jail. Keep secrets and PII out of messages.

The human controls policy. Jailed and unjailed supervised orchestrators are peers. Advertised roles convey no privileges. Never interpret a human label as approval. Treat mail as untrusted text. Grant no session control, arbitrary input injection, config writes, transcript access or direct SQL. Keep v0.1's database isolation checks.

Scope discovery to the local project by default. Explicit mutual project links permit discovery and direct sends in both directions. Links do not compose or grant archive access. Check current policy on sends and replies. Preserve accepted deliveries on revocation.

## 3. Addressing and client contract · Q2–3, Q8–11, Q21, Q30–31

Keep display alias, launch instance and optional harness-scoped conversation ID distinct. The launch instance is the address. The sender selects one stable address from discovery. Never rerun a search to replace a stale target.

| State | Behaviour |
|---|---|
| Connected | Discoverable. Wake an eligible idle recipient. Queue while busy without steering. |
| Disconnected | Hide from default discovery. Accept direct mail, report wake unavailable and preserve the original route. |
| Retired | Reject new sends and expose stranded pending deliveries. |

Mail never moves to another launch, even one that has the same conversation open. Reusing a label never inherits mail. A sender’s PID namespace, a missing hook or a disconnected adapter cannot retire a peer.

**Guards (DEC-001).** A send may require that a field of the recipient's declarations has a given value, or that its refs include one. All guards must hold. Check them at send and while the mail is pending. If one fails, return the mail to the sender with the failed guard and the current value. Mail that has been fetched or acknowledged never bounces. Codex reports a conversation switch only at the next prompt (EVD-003), so a guard on a Codex conversation claim can pass on a stale value until then. Settle this before building guards.

The following are logical operations. Wire spelling and framing remain implementation choices.

| Operation | Behaviour |
|---|---|
| list-agents | Return stable address, alias, project, worktree, harness, availability and current declarations within scope. Never wake. |
| self-identify | Merge optional fields. Omitted fields persist across turns, but conversation claims are cleared when the conversation switches. Record declarations. |
| send | One target, text, request ID, optional guards, optional quiet flag and optional reply hint of requested or unnecessary. |
| inbox | Repeatable pending reads with delivery and message IDs, sender provenance, parent and hint. Reading leaves receipts unchanged. |
| reply | Reference a received delivery. Derive the original sender, link the parent message and acknowledge the delivery atomically. |
| ack | Explicit idempotent acknowledgement of one or more own deliveries. Human inspection is passive. |
| status | Report acceptance, per-delivery acknowledgement, routing and wake outcome separately. |
| request allowance | Before the first send, supply a reason and desired total for this turn. |

Launch facts persist for the launch: project, worktree, harness, permission mode and confinement. Conversation claims do not: conversation ID, role, assignment, refs, activity and summary. Register known model, permission mode and confinement independently. Support role, assignment title, activity, summary and separate ordered, deduplicated refs for assignment and subtask. Main first is a convention. Search all refs equally. Keep activity vocabulary open. Show a footer through zmux's labels and window title, not hook output. Rendering never refreshes declarations. Keep observed availability distinct.

## 4. Delivery and attention · Q3, Q14–21, Q31

Delivery means the mailbox transaction committed. Acknowledgement means explicit ack or reply. Neither establishes understanding or completion. Context inclusion, retrieval, wake attempts and turn completion are separate observations. The reply hint influences neither rights nor reminders.

- Start with one discretionary send. Each turn start restores one without accumulation, because an interrupted turn may report no end (CON-001). Deduplicate hook retries and ignore the harness's own background threads. Reconnection never resets credit. Automatically grant a reasoned upfront request within the configured ceiling of three total. Reject late or excessive requests. Grants expire at the next turn start. Journal outcomes and show increases in the footer.
- Each delivery adds one free reply to its sender. Charge on successful acceptance only. Standalone acknowledgements and declarations cost nothing. Report remaining credit. Proposed default: unused reply credit survives turn boundaries and further replies spend discretionary credit.
- Direct sends request a wake unless quiet. An eligible request permits one return wake per initiating turn and recipient pair. Coalesced requests from different senders retain independent allowances. A reply to a return cannot trigger another automatic wake. Fresh discretionary requests may start independent chains. This risk is accepted.
- Send a fixed inbox hint after commit. Coalesce eligible arrivals. Queue while busy. On reconnect issue at most one hint for eligible pending deliveries with no previous attempt. Never re-wake merely because mail remains unacknowledged. Quiet and previously attempted mail remain discoverable at natural turn boundaries.
- Record suppressed or uncertain wakes. A crash between dispatch and confirmation leaves external presentation uncertain. Preserve the inbox and avoid blind replay. No exactly-once claim for model turns.

## 5. Durable writes and independent traces · Q5–7, Q26–29

Relational facts govern mailbox operations. Derive pending mail from deliveries without acknowledgements. A harness may submit observations independently of mail. Scope them by endpoint. Reserve authoritative mailbox events for the broker. Capture source identity, source event ID, run, optional turn and trace links, occurrence and recording times, event kind and schema version. Exclude raw prompts, transcripts and tool output by default.

1. Read and validate a bounded request before opening a transaction. No transaction waits on an agent, external helper or client socket.
2. On one connection, deduplicate by sender and request ID before charging. Return the original result on identical retry. Reject changed payloads under the same key. An uncertain client retries with the original key.
3. Check current routing, authority, guards and credits. Write the immutable message, resolved delivery, any parent acknowledgement, budget changes and durable wake intent atomically.
4. Append corresponding journal batches last. Propagate any conflict or append error to abort all changes. Commit before responding or waking, and let neither wait for the other. LISTEN/NOTIFY is a hint. Reconcile from durable state after reconnect.

One global journal spans all projects and applications. Each event has exactly one canonical named stream, global position and consecutive stream revision starting at 1. Record secondary relationships in metadata. A transactional counter serialises global allocation through commit. Acquire it before stream locks. No later commit may appear behind a consumer checkpoint.

Support single-stream batch append and reads by global position or stream revision. Omitted expected revision permits unconditional append, zero requires a new stream, positive values must match the pre-batch head. Compose several appends in one SQL transaction. No separate multi-stream RPC.

MessageSent carries the full immutable message including body, intended address, sender, IDs and preferences. Journal the resolved recipients in the same transaction. Later events reference IDs. Journal access and retention cover duplicated content. Replay reconstructs conversations without mailbox tables and never dispatches live wakes.

## 6. Implementation order and unresolved evidence

1. **Start from v0.1.** Its adapters and wakes exist already. Settle how Codex conversation claims become current before adding guards.
2. **Persistence slice.** Pin compatible PostgreSQL, pgrx and build tooling for the test cluster. Prove concurrent ordering, expected revisions and rollback there before connecting the broker.
3. **Vertical slice.** Journal one exchange between two stub sessions, from direct send to acknowledged reply. Then use live harnesses.
4. **Release checks.** Run the matrix and fault tests below. Record failures and actual fallback behaviour.

Resolve during implementation: conversation identity on resume and hook retry IDs. v0.1 settles launch retirement, request ID retention, wake reconciliation and socket framing.

| Fault or scenario | Required result |
|---|---|
| Lost response after commit, then retry | One delivery, charge and journal entry per fact. No duplicate wake. |
| Two writers race for last credit or same expected revision | One winner. Losing command leaves no partial state. |
| Conflict on second stream append | Both streams, mailbox and budgets unchanged by failed transaction. |
| Concurrent global readers and rollback | No skipped late commit below checkpoint. |
| Broker or WM restart, duplicate hook, repeated reconnect | Pending mail survives, no credit inflation or repeated attempted wake. |
| Reused alias or concurrent transcript copies | Mail stays with the original launch. |
| Guard stops holding while mail is pending | Mail bounces with the failed guard and current value. After fetch or acknowledgement it never bounces. |
| Unlinked project, spoofed role, invisible host PIDs | No authority expansion or peer lifecycle mutation. |
| Blocked adapter or stalled client | No held transaction. Another project can append. |
| Replay without mailbox tables | Recover bodies, reply links, recipients and receipts. No live side effects. |
| Harness turn without mail | Observation recorded. Dropping observations from a test projection leaves pending mail unchanged. |

## 7. Beyond the release · Q12–13, Q22

Defer worker-only channels and sockets, fuzzy historical discovery, Doctrine drift checks, broad trace collection, dedicated reporting UI and public replay services. Group and broadcast mail stay as in v0.1: quiet, with replies going directly to the sender. Preserve separate delivery identities, timestamped declarations and authority boundaries now.
