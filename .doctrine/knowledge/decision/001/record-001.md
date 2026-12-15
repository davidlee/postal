# DEC-001: Address by launch; discovery may be stale; guarded sends bounce

Decided by the user, 2026-12-15, on RV-001 F-1, F-2 and F-10.

## Identity layers

```
launch        zmx instance NAME@PID-CREATED; proved by its own socket; fixed for its life
  └ conversation   harness session ID; changes on /resume, /clear; reported by the adapter
      └ turn
```

- **Authority and the endpoint belong to the launch.** The launcher starts a socket for each
  launch, as the zmx-state relay does (`~/flakes/agents/launch-relay.nix`), and binds it into
  that jail only. The socket is the identity. No client ID comes from the environment.
- **The conversation is a claim the launch makes.** The broker records each switch as a route
  event.

**Limit, noted 2026-12-15** (from the Astra review in CHR-002). The socket proves the launch only for a jailed caller. The
relay's sockets sit in `/run/user/<uid>`, and every unjailed process runs as that user, so it can open any launch's socket.
For unjailed launches this prevents mix-ups, not impersonation. The choice is unchanged.

**Added 2026-12-15** (user, CHR-002). The launcher passes the socket's path in an environment variable, jailed or not. The
variable locates the socket. The broker still takes the sender from the socket, so no identity comes from the environment.

## Addressing

- A send names a launch.
- Discovery (by refs, task, role, harness, worktree) returns launches. A result can be stale.
- The broker never re-routes. If a guard fails, the mail goes back to the sender.

## Guards

A send may carry guards on the recipient's declarations, for example `{ref = "SL-030"}` or
`{conversation = "<id>"}`.

- **Semantics.** Equality on a declared field, or membership for `refs`. All guards must hold.
  No selector language.
- **Checked at send.** A failing guard rejects at once with a bounce status.
- **Checked while pending.** If the recipient's declarations change before it fetches or acks
  the mail, and a guard stops holding, the delivery bounces back to the sender.
- **Never after fetch or ack.** Once fetched or acked, the mail stays delivered.
- **The bounce** names the failed guard and the recipient's current value.

## Declarations

- **Launch facts** persist for the launch: project, worktree, harness, confinement, permission
  mode.
- **Conversation claims** are cleared when the conversation switches (`/resume`, `/clear`):
  refs, task, summary, the conversation ID itself. Guards on them then fail safe.

## Consequences and open items

- The launch ID is the zmux SL-001 instance handle. Retirement is host evidence that the
  instance is gone, or an explicit launcher close. A disconnect is not retirement.
- CHR-001 must establish that each harness reports a conversation switch reliably. If one
  doesn't, its conversation claims cannot be trusted to clear.
- Humans have no launch. They use one host-only human endpoint, a fixed socket that is never
  bound into a jail (user, 2026-12-15, RV-001 F-13). Anything that connects there sends as
  "human". Unjailed host agents share the UID and can reach it too, so it proves "not a jail",
  not human authorship (brief-full Q1: never treat a human label as approval). Admin operations
  use a separate host-only socket.
- This revises brief-full Q2 (conversation fallback after retirement) and Q9–Q11
  (one-layer declarations). CHR-002 carries the changes into the briefs.
