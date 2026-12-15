# a few float-related improvements it'd be nice to have in the backlog:
  - float / pin have identifiable chrome
  - minimise-in-place (for floating / vertically stacking windows) - double click titlebar
  - intelligent / positional float re-attachment heuristic (TBD what that means)
  - floats: move / resize to extent commands (e.g. sceen edges / ratios) v0 a few float-related improvements it'd be nice to have in the backlog:
  - float / pin have identifiable chrome
  - minimise-in-place (for floating / vertically stacking windows) - double click titlebar
  - intelligent / positional float re-attachment heuristic (TBD what that means)
 a few float-related improvements it'd be nice to have in the backlog:
  - float / pin have identifiable chrome
  - minimise-in-place (for floating / vertically stacking windows) - double click titlebar
  - intelligent / positional float re-attachment heuristic (TBD what that means)
  - floats: move / resize to extent commands (e.g. sceen edges / ratios)

14 a few float-related improvements it'd be nice to have in the backlog:
  - float / pin have identifiable chrome
  - minimise-in-place (for floating / vertically stacking windows) - double click titlebar
  - intelligent / positional float re-attachment heuristic (TBD what that means)
  - floats: move / resize to extent commands (e.g. sceen edges / ratios) December 2026 · Local Linux deployment · Q numbers refer to brief.md. This document stands alone. Acceptance criteria describe work to verify.

## 1. Release contract

A supervised Claude Code, Codex or pi session can find a specific peer, ask a question and receive a reply across the existing zmux confinement boundary. The human never copies text between terminals.

Test all six directed pairings. Hold the answer until the requester is idle. Grade each direction independently.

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
| Janet CLI | Line-oriented human and script access to the same API |
| Harness adapters | Implicit caller identity, tools, fixed inbox hints, hook events and footer |
| PostgreSQL with Rust/pgrx | Relational mailbox and reusable journal extension |
| Nix | Packages, migrations, service configuration and disposable test environment |

Keep the broker outside zmux. Use one local database across projects, outside checkouts. Trusted reporting clients may read views. Route all application mutations through the broker. No network service, cloud account or model key is needed for the mailbox.

Share a restricted socket within a project jail. The endpoint bounds authority and permissible origins. The adapter takes clientID from the ZMX-derived launch environment. Omit sender overrides from model tools. Reject unknown or inconsistent bindings and acknowledgements for another active identity. Peers sharing the endpoint can deliberately impersonate one another. This design guards against accidents. Keep secrets and PII out of messages.

The human controls policy. Jailed and unjailed supervised orchestrators are peers. Advertised roles convey no privileges. Never interpret a human label as approval. Treat mail as untrusted text. Grant no session control, arbitrary input injection, config writes, transcript access or direct SQL. Verify the jail cannot reach the host’s passwordless database login.

Scope discovery to the local project by default. Explicit mutual project links permit discovery and direct sends in both directions. Links do not compose or grant archive access. Check current policy on sends, replies and fallback. Preserve accepted deliveries on revocation.

## 3. Addressing and client contract · Q2–3, Q8–11, Q21, Q30–31

Keep display alias, launch instance, harness run and optional harness-scoped conversation ID distinct. The sender selects one stable address from discovery. Never rerun a search to replace a stale target.

| State | Behaviour |
|---|---|
| Connected | Discoverable. Wake an eligible idle recipient. Queue while busy without steering. |
| Disconnected | Hide from default discovery. Accept direct mail, report wake unavailable and preserve the original route. |
| Retired | Attempt fallback to a unique authorised continuation of the same conversation. Otherwise reject new sends and expose stranded pending deliveries. |

The addressed ZMX instance wins even if another session has the transcript open. Only confirmed retirement permits fallback. Retain the original address and delivery ID, and record the actual receiving run. Reusing a label never inherits mail. A sender’s PID namespace, a missing hook or a disconnected adapter cannot retire a peer.

The following are logical operations. Wire spelling and framing remain implementation choices.

| Operation | Behaviour |
|---|---|
| list-agents | Return stable address, alias, project, worktree, harness, availability and current declarations within scope. Never wake. |
| self-identify | Merge optional fields. Omitted fields persist across turns. Record declarations. |
| send | One target, text, request ID, optional quiet flag and optional reply hint of requested or unnecessary. |
| inbox | Repeatable pending reads with delivery and message IDs, sender provenance, parent and hint. Reading leaves receipts unchanged. |
| reply | Reference a received delivery. Derive the original sender, link the parent message and acknowledge the delivery atomically. |
| ack | Explicit idempotent acknowledgement of one or more own deliveries. Human inspection is passive. |
| status | Report acceptance, per-delivery acknowledgement, routing and wake outcome separately. |
| request allowance | Before the first send, supply a reason and desired total for this turn. |

Register known model, permission mode and confinement independently. Support role, assignment title, activity, summary and separate ordered, deduplicated refs for assignment and subtask. Main first is a convention. Search all refs equally. Keep activity vocabulary open. At every end hook print a local footer even without a tool call. Show all populated fields initially, then the configured selection with changes highlighted. Rendering never refreshes declarations. Keep observed availability distinct.

## 4. Delivery and attention · Q3, Q14–21, Q31

Delivery means the mailbox transaction committed. Acknowledgement means explicit ack or reply. Neither establishes understanding or completion. Context inclusion, retrieval, wake attempts and turn completion are separate observations. The reply hint influences neither rights nor reminders.

- Start with one discretionary send. Each distinct end hook restores one without accumulation. Deduplicate hook retries. Reconnection never resets credit. Automatically grant a reasoned upfront request within the configured ceiling of three total. Reject late or excessive requests. Grants expire at turn end. Journal outcomes and show increases in the footer.
- Each delivery adds one free reply to its sender. Charge on successful acceptance only. Standalone acknowledgements and declarations cost nothing. Report remaining credit. Proposed default: unused reply credit survives turn boundaries and further replies spend discretionary credit.
- Direct sends request a wake unless quiet. An eligible request permits one return wake per initiating turn and recipient pair. Coalesced requests from different senders retain independent allowances. A reply to a return cannot trigger another automatic wake. Fresh discretionary requests may start independent chains. This risk is accepted.
- Send a fixed inbox hint after commit. Coalesce eligible arrivals. Queue while busy. On reconnect issue at most one hint for eligible pending deliveries with no previous attempt. Never re-wake merely because mail remains unacknowledged. Quiet and previously attempted mail remain discoverable at natural turn boundaries.
- Record suppressed or uncertain wakes. A crash between dispatch and confirmation leaves external presentation uncertain. Preserve the inbox and avoid blind replay. No exactly-once claim for model turns.

## 5. Durable writes and independent traces · Q5–7, Q26–29

Relational facts govern mailbox operations. Derive pending mail from deliveries without acknowledgements. A harness may submit observations independently of mail. Scope them by endpoint. Reserve authoritative mailbox events for the broker. Capture source identity, source event ID, run, optional turn and trace links, occurrence and recording times, event kind and schema version. Exclude raw prompts, transcripts and tool output by default.

1. Read and validate a bounded request before opening a transaction. No transaction waits on an agent, external helper or client socket.
2. On one connection, deduplicate by sender and request ID before charging. Return the original result on identical retry. Reject changed payloads under the same key. An uncertain client retries with the original key.
3. Check current routing, authority and credits. Write the immutable message, resolved delivery, any parent acknowledgement, budget changes and durable wake intent atomically.
4. Append corresponding journal batches last. Propagate any conflict or append error to abort all changes. Commit before responding or waking. LISTEN/NOTIFY is a hint. Reconcile from durable state after reconnect.

One global journal spans all projects and applications. Each event has exactly one canonical named stream, global position and consecutive stream revision starting at 1. Record secondary relationships in metadata. A transactional counter serialises global allocation through commit. Acquire it before stream locks. No later commit may appear behind a consumer checkpoint.

Support single-stream batch append and reads by global position or stream revision. Omitted expected revision permits unconditional append, zero requires a new stream, positive values must match the pre-batch head. Compose several appends in one SQL transaction. No separate multi-stream RPC.

MessageSent carries the full immutable message including body, intended address, sender, IDs and preferences. Journal the resolved recipients in the same transaction. Later events reference IDs. Journal access and retention cover duplicated content. Replay reconstructs conversations without mailbox tables and never dispatches live wakes.

## 6. Implementation order and unresolved evidence

1. **Local adapter spike, owned locally.** Verify real wrapper identity, end hooks and idle wake. Candidate paths are Codex queue by thread UUID under the existing --no-daemon wrapper, Claude custom MCP channels and pi extension triggerTurn. Verify account flags, sandbox reachability and busy behaviour separately. No mechanism is presumed proven.
2. **Persistence slice.** Pin compatible PostgreSQL, pgrx and build tooling. Install in a disposable cluster. Prove concurrent ordering, expected revisions and rollback before adding live adapters.
3. **Vertical slice.** One broker, two stub sessions, Janet client, direct send through acknowledged reply. Substitute jailed Codex and one live peer. Then add the third harness and exercise all directions.
4. **Release checks.** Run the matrix and fault tests below. Record failures and actual fallback behaviour.

Resolve during implementation: reliable host evidence of launch retirement, conversation identity on resume, hook retry IDs, request ID retention across client retries, wake reconciliation after uncertain dispatch, and bounded versioned socket framing. Proposed defaults are explicit launcher closure or confirmed host-side end, and one stable request ID per logical client operation. Choose concrete byte limits and timeouts against the adapter spike.

| Fault or scenario | Required result |
|---|---|
| Lost response after commit, then retry | One delivery, charge and journal entry per fact. No duplicate wake. |
| Two writers race for last credit or same expected revision | One winner. Losing command leaves no partial state. |
| Conflict on second stream append | Both streams, mailbox and budgets unchanged by failed transaction. |
| Concurrent global readers and rollback | No skipped late commit below checkpoint. |
| Broker or WM restart, duplicate hook, repeated reconnect | Pending mail survives, no credit inflation or repeated attempted wake. |
| Reused alias, concurrent transcript copies, ambiguous successor | Original launch wins until retired. Ambiguity is surfaced. |
| Unlinked project, spoofed role, invisible host PIDs | No authority expansion or peer lifecycle mutation. |
| Blocked adapter or stalled client | No held transaction. Another project can append. |
| Replay without mailbox tables | Recover bodies, reply links, recipients and receipts. No live side effects. |
| Harness turn without mail | Observation recorded. Dropping observations from a test projection leaves pending mail unchanged. |

## 7. Beyond the release · Q12–13, Q22

Defer worker-only channels and isolated sockets, group and broadcast delivery, fuzzy historical discovery, Doctrine drift checks, broad trace collection, dedicated reporting UI and public replay services. Future group mail stays quiet and replies go directly to the sender. Preserve separate delivery identities, timestamped declarations and authority boundaries now.
