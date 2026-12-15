This is a considerably better v0.1 than the one we arrived at here. The local rework has done a good job of separating the product from the interesting infrastructure projects it might eventually spawn.

**I'd approve the direction, but I'd want another revision before treating this as an implementation contract.** There are several distributed-state problems hiding behind fairly innocuous sentences, particularly around wakes, identity and turn accounting.

I've reviewed the [attached specification](https://chatgpt.com/library?file_id=libfile_0f4ac227227081919abdc18e938cacab) as authoritative. I'm taking the cited local experimental findings at face value.

## 1. Decisions I would retain

| Decision | Assessment |
|---|---|
| Drop pgrx and the event store | Correct. Probably the biggest improvement. |
| TypeScript adapters and CLI | Sensible consolidation given the harness ecosystem. |
| One socket per launch | Substantially cleaner authority model, provided the launcher can deliver it. |
| Launch-addressed mail without conversation fallback | Good simplification. Removes an entire category of ambiguous routing. |
| Fixed send cap with free first replies | Better cost-benefit ratio than our previous elaborate credit model. |
| Group and broadcast support | Cheap given the underlying delivery model. |
| Quiet replies to replies | Simple, intelligible and reasonably effective. |
| Human queues and tail first | Excellent prioritisation. Human observability will make debugging much cheaper. |
| No terminal injection | Strong architectural constraint worth preserving. |
| Start-of-turn accounting | Correct response to the actual harness evidence. |

In particular, I would resist the temptation to reintroduce the event store during implementation. The relational model leaves ample room for it later.

---

## 2. Findings requiring resolution

### F1. Addressing by name defeats part of the launch identity guarantee

**High · §4, lines 70–72**

> A sender picks a launch from discovery and sends to it by name.

Consider:

1. Alice discovers `reviewer.3`.
2. Alice spends five minutes preparing a detailed question.
3. `reviewer.3` exits.
4. Another launch acquires that name.
5. Alice sends her question.

The new launch receives the message. Every stated storage invariant holds. The user-visible addressing guarantee has nevertheless failed.

The existing name-reuse acceptance test would pass.

**Recommendation:** discovery returns both a display name and an opaque launch identifier. Agent tools address by identifier. The human CLI can retain convenient name resolution, with the explicit semantics of addressing the current occupant.

This also removes the need for the application protocol to understand the internal construction of `NAME@PID-CREATED`.

Add a test covering replacement **between discovery and send**.

### F2. The wake protocol contains a lost-notification race

**High · §6, lines 135–137**

> A launch has at most one outstanding hint, cleared when it reads its inbox or starts a turn.

This needs a precise concurrency model.

Consider an implementation where the inbox query and hint clearance happen separately:

1. B reads its inbox, obtaining M1.
2. A sends M2.
3. The broker sees an outstanding hint and suppresses another.
4. B's inbox operation clears the hint.
5. B finishes its turn without seeing M2.

M2 is durable but may sit unattended indefinitely.

There is a second ambiguity around clearing on turn start. Does that mean the adapter has successfully presented a pending-mail notification? What happens if the turn-start report arrives before the pending-mail check?

**Recommendation:** associate hints with a bounded set of deliveries, or a recipient-local delivery watermark.

An inbox read clears the outstanding hint only through the deliveries covered by its snapshot. A later arrival remains eligible for notification.

I'd specify the invariant and leave the mechanism to implementation:

> A delivery must not lose its notification eligibility because of an inbox read or turn-start operation that did not cover it.

This is probably the most important correctness issue in the document.

### F3. Wake dispatch and wake eligibility are conflated

**High · §4, §6, §7**

There are several distinct facts here:

- A delivery warrants a wake.
- A wake has been scheduled.
- A wake attempt has crossed the external harness boundary.
- The adapter has reported its result.
- A turn has subsequently started.

The specification currently has three reported wake outcomes:

```text
requested | unavailable | uncertain
```

Those don't quite describe the lifecycle.

For instance, unanswered questions include:

- Is a disconnected recipient's wake `unavailable` or pending?
- Is a coalesced delivery `requested`?
- Where is `quiet` represented?
- Can `unavailable` become eligible again?
- What if the broker dies after commit but before attempting dispatch?

I'd separate **delivery state**, **notification disposition** and **attempt outcome**.

| Dimension | Illustrative values |
|---|---|
| Delivery | Pending, acknowledged, stranded |
| Notification | Quiet, pending, coalesced, attempted |
| Attempt result | Requested, unavailable, uncertain |

The important property is that `uncertain` means an external effect **might already have happened**. A committed wake request that nobody has attempted yet must remain recoverable.

The current restart test just says “No repeated wake.” That can accidentally reward an implementation that never recovers unsent wakes.

### F4. Responding to the sender must not gate delivery

**High · §7, line 178**

> Commit, then respond, then wake.

I'd change this immediately.

Suppose the sender stops reading its socket after commit. A sequential implementation can indefinitely delay wake dispatch despite the recipient being healthy.

There are two independent consequences of a successful commit:

```mermaid
flowchart TD
    C[Commit message and wake intent]
    C --> R[Return result to sender]
    C --> D[Dispatch eligible wake]
    D --> O[Record attempt outcome]
```

Neither should wait for the other.

This also clarifies the distinction between the initial send response and a subsequent `status` query. The send response can report committed delivery and current wake disposition. A later adapter result updates the latter.

### F5. Request IDs do not yet establish the advertised retry guarantee

**High · §5, line 110**

> The adapter creates the request ID, so a retry after a lost response reuses it.

That only follows if the adapter survives and recognises the retry as the same logical operation.

| Failure | Can the adapter reuse the ID? |
|---|---|
| Broker connection drops | Usually |
| Broker restarts | Usually |
| MCP server restarts | Unspecified |
| Harness retries a tool invocation | Unspecified |
| Model independently decides to send again | Generally no |

I'm comfortable with a deliberately limited guarantee for v0.1. I'd document it explicitly.

> Postal guarantees idempotency for repeated requests carrying the same launch identity and request ID. Adapters preserve request IDs across transport retries. Independent tool invocations may constitute distinct sends.

Also specify that `reply` has the same retry semantics as `send`, and that retries are resolved before cap and recipient-liveness checks.

An originally successful request should remain successful on retry even if the recipient has since retired.

### F6. The socket identity model depends on a confinement capability that hasn't been established

**High · §3, lines 53–56**

This is the place where I most want to see the local integration evidence.

Earlier, you described project agents as generally sharing a jail. The revised specification says:

> Each launch has its own socket, bound into that launch's jail and no other.

That's a meaningful architectural change.

The relevant question is whether launches actually occupy separate mount namespaces, or whether they share a filesystem environment in which all launch sockets are accessible.

If the latter, socket possession still supplies useful accidental-impersonation protection through the default adapter configuration, but it doesn't establish exclusive identity.

The release checks are impressively specific about Postgres isolation while omitting equivalent checks for the primary authority mechanism.

Add:

- Launch A cannot connect to launch B's socket.
- Neither jailed launch can reach the human or admin socket.
- A retired endpoint cannot acquire the identity of a replacement launch.
- Broker restart preserves or safely reconstructs endpoint bindings.
- Multiple launches in the same project jail are tested explicitly.

I'd move this verification into Step 2 alongside jailed wake trials.

---

## 3. Important specifications that are currently underspecified

### F7. What guarantees that turn accounting survives a broker restart?

**Medium–high · §6–7**

The cap is reset on a new turn. Presumably the broker maintains a turn identity or generation.

Where?

If it's entirely in memory, restarting the broker can restore the send allowance. Likewise reconnecting an adapter may inadvertently count as a new turn.

There are also duplicate, delayed and reordered turn reports to consider.

I'd specify these invariants:

- A recognised turn start is idempotent.
- Reconnection preserves the current turn's consumption.
- Broker restart preserves the current turn's consumption.
- An old report cannot reset a newer turn's allowance.
- No cap consumption occurs for an idempotent retry.
- The free first reply is allocated atomically.

That final point needs a dedicated test. Two concurrent replies to the same delivery mustn't both obtain the free reply.

Whether these are strong security guarantees or best-effort cost controls should be explicit. A socket authenticating a launch doesn't independently authenticate its declaration that a new turn has begun.

### F8. The specification assumes a bidirectional adapter protocol

**Medium–high · §3, §6, §10**

The architecture diagram implies a persistent adapter connection that supports both:

- Adapter-initiated requests.
- Broker-initiated wake instructions.

That's a more consequential decision than the open question about message framing suggests.

You need to define:

- Whether each launch has exactly one active wake-capable connection.
- Whether auxiliary connections are permitted.
- What happens when a replacement adapter connects before its predecessor disconnects.
- How an obsolete connection's disconnect is prevented from marking its replacement unavailable.
- Whether concurrent requests are correlated.
- What happens when a wake operation hangs for ten seconds.

The Codex latency makes the last point particularly relevant.

I'd introduce the concept of an **adapter attachment**, distinct from a launch and a socket endpoint. Give each attachment a generation. Only the current attachment controls presence and receives wake instructions.

This is a small abstraction that will eliminate a surprising number of lifecycle races.

### F9. The storage model is incomplete

**Medium · §7**

The three immutable tables are a good domain core.

But the application also needs durable or reconstructable state for:

| State | Why |
|---|---|
| Launch registrations | Addressing and recovery |
| Retirement | Distinguishing dead from disconnected |
| Directory declarations | Discoverability after restart |
| Idempotency | Returning original outcomes |
| Turn accounting | Cap enforcement |
| Wake requests and attempts | Crash recovery |
| Reply relationships | Free reply and wake eligibility |
| Attachment identity | Preventing stale updates |

You don't need a schema in this document. You do need to say which of these must survive broker restart and which can safely be reconstructed.

There's also a small inconsistency:

> Pending mail is a view: deliveries with no acknowledgement.

That includes stranded deliveries. Is stranded a specialised pending state? Does it appear in `queues`? Can the human inspect it?

I'd explicitly distinguish outstanding deliveries from actionable inbox contents.

### F10. `postal tail` and the footer are untrusted rendering surfaces

**Medium · §3, §5**

Peer-supplied text is being rendered into:

- Terminal output.
- Window titles.
- ZMX labels.
- Human-facing shell pipelines.
- Potentially model context.

The line-oriented CLI contract alone implies that embedded newlines need an escaping convention.

I'd add a small output contract covering control characters, multiline text, maximum displayed lengths and terminal-safe rendering. Preserve original message bodies in storage.

Also specify whether `tail` prints message bodies by default. Given its all-project scope, I'd make the default a compact envelope and preview, with an explicit full-body option.

### F11. The launcher's authority needs an operational contract

**Medium · §3–4**

The specification establishes an admin socket but says little about what it does.

I would expect something approximately equivalent to:

```text
register-launch
retire-launch
reconcile-launches
```

There are some decisions here with architectural consequences:

- Does the launcher obtain the socket before creating the jail?
- Can a launch proceed if Postal is unavailable?
- Can an existing launch acquire Postal support after broker recovery?
- Is Postal allowed to prevent a coding session from starting?

My recommendation is **fail open for launching the agent, fail closed for establishing messaging authority**. A broken mailbox shouldn't take down your development environment.

---

## 4. One feature I'd reconsider for v0.1

### Group and broadcast messages

I don't object to the relational design. One message and several deliveries is natural.

I do wonder whether their utility justifies the additional behaviour in the first release.

Your two priority use cases are:

1. Collaboration with a specific peer.
2. Directing multiple pi orchestrators.

Quiet group mail doesn't accomplish the second when those orchestrators are idle. The one-to-many release check actually requires multiple direct sends.

Group mail additionally introduces:

- Membership snapshot semantics.
- Empty and partially disconnected audiences.
- Per-recipient status.
- Potentially large inbox fan-out.
- Multiple free replies.
- More complex wake suppression.

I'd keep the underlying support for multiple deliveries and consider shipping the addressing operations immediately after the six pairings pass.

This is a sequencing suggestion rather than a strong objection.

---

## 5. Architectural changes I'd make before implementation

### A. Treat wake dispatch as a transactional outbox

You've already designed most of one.

Make that explicit. The database owns pending work. The broker schedules dispatch and records outcomes. `LISTEN/NOTIFY` accelerates discovery of work.

This also provides a clean answer to how dispatch survives restarts and why a stalled sender doesn't matter.

No general event store required.

### B. Keep the database transaction boundary narrow and central

The atomic operation is approximately:

```text
accept-send or accept-reply
  resolve idempotency
  validate recipient and authority
  consume allowance
  insert message
  insert deliveries
  acknowledge parent if applicable
  create notification intent
```

I'd implement this through a small, explicit transactional interface in Lisp, with database constraints protecting invariants that can be expressed relationally.

The implementation should make it difficult for an adapter or alternative application entry point to accidentally bypass that transaction.

### C. Model four independent lifecycles

| Lifecycle | Authority |
|---|---|
| Launch | Launcher and host |
| Adapter attachment | Broker |
| Conversation | Harness |
| Turn | Harness |

The document already distinguishes most of these implicitly. Naming them explicitly would substantially improve the design.

A disconnected adapter, switched conversation, interrupted turn and retired launch are four different events with different consequences.

---

## 6. Testing strategy

The release checks are unusually good for a project at this stage. I'd supplement them with a small **state-machine test suite**.

The highest-value cases are interleavings:

| Interleaving | Required invariant |
|---|---|
| Discover → retire → reuse name → send | No unintended replacement recipient |
| Read inbox → concurrent arrival → clear hint | New arrival retains notification eligibility |
| Commit → sender stalls | Recipient dispatch proceeds |
| Commit → broker crashes before dispatch | Eligible wake remains recoverable |
| Dispatch → broker crashes before recording | No automatic duplicate dispatch |
| New attachment → old attachment disconnects | New attachment remains connected |
| Two first replies race | At most one free reply and eligible return wake |
| Retry → recipient retires | Original acceptance result returned |
| Broker restart mid-turn | Consumed allowance preserved |
| Group send → membership changes | Original recipient snapshot preserved |

This is where I'd spend the testing budget. A relatively small pure reference model plus generated command sequences against disposable Postgres would be particularly appropriate.

Real harness end-to-end tests should establish the adapter assumptions. They shouldn't bear the whole burden of verifying mailbox correctness.

---

## 7. Build order

I'd make one adjustment to the proposed sequence.

| Step | Deliverable |
|---|---|
| 1 | Foundations, disposable database, harness contract fixtures |
| 2 | Jailed wake, socket isolation and turn-boundary trials |
| 3 | Launch registration, attachment lifecycle and reconnection |
| 4 | Durable send, inbox, reply, ack and human inspection |
| 5 | Wake dispatch and recovery with stub adapters |
| 6 | Turn accounting and concurrency tests |
| 7 | Real adapters and six directed pairings |
| 8 | Group addressing and remaining polish |

I'd avoid treating “Broker, database and stub harness” as one implementation unit. It contains nearly all the difficult design work.

---

## Overall verdict

The local revision has made the right strategic cuts. In particular, removing the reusable event infrastructure, choosing TypeScript for harness integration, and grounding wake behaviour in actual experiments are substantial improvements.

The remaining weakness is that **the specification is considerably more precise about normal behaviour than about transitions between states**.

That's especially important here because the original reason for building Postal was a lifecycle bug in hcom.

My priority order would be:

1. Fix discovery-to-send identity.
2. Establish the socket isolation assumptions experimentally.
3. Specify wake eligibility, dispatch and recovery.
4. Define attachment and turn lifecycles.
5. Strengthen retry and concurrency guarantees.

After that, I'd start building. I wouldn't expand the product design further.
