# CHR-002: Rescope: current v0.1 brief becomes v0.2; author a tighter v0.1

Decided on RV-001 F-15, 2026-12-15. The current `docs/brief-v0.1.md` becomes the v0.2 target. A
new v0.1 is scoped more aggressively against zmux RFC-001 R1–R10.

**Starting proposal (from F-15), to settle when the new v0.1 is drafted:**
- **In v0.1:** a relational mailbox. Immutable messages, deliveries and acks in plain tables,
  pending mail derived by a view, LISTEN/NOTIFY as the wake hint. Keep the request-ID retry
  check and short transactions.
- **Out until a consumer needs them:** the global journal (streams, revisions, pgrx), harness
  observations, the credit and allowance system (a fixed per-turn cap may do), mutual project
  links.
- **Weigh:** fewer languages (R2: "cheap to add a harness").

**Also settle in the rewrite (RV-001 rulings, 2026-12-15):**
- **Database gate (F-19, blocker).** Under DEC-001 a jail reaches only its own broker socket.
  Release criteria:
  1. A nix check asserts `exposePostgres = false` on every jail launcher that binds a postal
     endpoint.
  2. No `PGPASSWORD`, `.pgpass` or `PG*` variables inside a jail.
  3. A release test: from a jail, `psql` over `/run/postgresql` and over 127.0.0.1 both fail.
  4. The broker uses a dedicated role that is not a superuser.
- **Human endpoint (F-13).** Per DEC-001: one host-only human socket. The CLI follows CON-005 in
  zmux: line-oriented by default, JSON only behind a flag. Put Emacs and zp in v0.1, or record
  the R9 cut.
- **pgrx (F-14).** Moot if the journal leaves v0.1. Otherwise state the NixOS system-config,
  superuser and PG 18 support requirements.
- **Groups and broadcast (F-16).** Keep a minimal quiet group/broadcast send, or record the R1
  cut.
- **Footer (F-7).** Render through zmux's advertise/label path (`advertise.sh`, zmx labels,
  the window title), not hook stdout.
- **pi launchers (F-11).** v0.1 supports jailed pi via jpi only. pox is deferred because it
  needs its own socket bind (zmux IMP-011).
- **Brief disagreements (F-17).** v0.1 becomes the single source for release scope.

**Order.** After the CHR-001 spikes, which decide what wake v0.1 can promise per harness.

**Related:** RV-001 (F-15, F-16, F-17), CHR-001, RFC-001.

## Settled (user, 2026-12-15)

The user accepted the recommended scope. `docs/brief-v0.1.md` is the release scope and `docs/brief-v0.2.md` the next target.
`docs/brief-full.md` keeps its Q numbers, with **Revised** notes.

| Topic | v0.1 |
|---|---|
| Journal, pgrx, harness observations | Cut |
| Credits | A fixed cap per turn. A reply to a reply is quiet, because a cap alone does not stop reply loops. |
| Groups and broadcast | Kept, always quiet |
| Emacs and zp | Cut. Shell CLI only, with `queues` and `tail` first (user). |
| Languages | Common Lisp broker; TypeScript adapters and CLI |
| Guards (DEC-001) | Deferred to v0.2. DEC-001 stands. |
| Claude wake | Inbox socket |
| Cross-project links | Cut |

**User's notes.**
- The commonest use is Claude or Codex as owner, with the other or pi as reviewer or collaborator. Next is a Claude
  orchestrator with pi orchestrators.
- Claude to Claude is not a leading concern: agent teams already cover it. It is not in the release gate.
- Codex after Esc does not matter in practice: an Esc is nearly always followed by a message.

**Found while drafting.**
- Claude, like Codex, has only been woken on the host (EVD-007, EVD-010). Both need a trial from inside a jail.
- The host's peer authentication maps the user's account to a superuser role, so a separate broker role needs a NixOS change.

**Proposed text for zmux RFC-001** (a separate repository, not edited):
- R1: "postal v0.1 covers one project. Group and broadcast messages are kept and never wake. Cross-project messaging is
  deferred to v0.2."
- R9: "postal v0.1 ships the shell surface only. Emacs and zp are deferred."

## Astra review (2026-12-15)

Review of v0.1: [`astra-review.md`](astra-review.md). Its line numbers refer to commit `ab42afc`. Dispositions:

| Finding | Ruling | Result in `docs/brief-v0.1.md` |
|---|---|---|
| F1 name reuse between discovery and send | Accepted | Agents address by launch ID; the CLI also takes names (§4) |
| F2 lost-notification race | Accepted | A read settles the hint only for the mail it covered (§6) |
| F3 wake states conflated | Accepted, simpler fix | Delivery state, plus one wake status instead of two dimensions (§6). Coalesced mail shares its hint's status. |
| F4 response gates the wake | Accepted | Independent after commit (§7) |
| F5 retry guarantee overstated | Accepted | Limits stated; covers `reply` and `ack` (§5) |
| F6 socket isolation not established | Partly accepted | See below |
| F7 turn accounting and restarts | Accepted | Invariants and fault checks (§6 to §8). Stated as a cost limit, not security. |
| F8 adapter attachments | Accepted | Newest attachment wins (§4). EVD-003 already shows overlapping Codex connections. |
| F9 storage incomplete | Accepted | What survives a restart; stranded mail is not pending (§7) |
| F10 untrusted rendering | Accepted | Escaping, length limits, previews (§5) |
| F11 launcher contract | Accepted | Agents start without postal and can register later (§3) |
| §4 defer groups | Sequencing only | Still in v0.1, built last (§9) |
| §5A transactional outbox | Accepted | The tables hold the wakes still due (§7) |
| §5B narrow transaction | Accepted | The broker is the only writer, one transaction per request (§7). Code structure is for the design. |
| §5C four lifecycles | Accepted | Named in §4 |
| §6 interleaving tests | Accepted | Added to the fault checks. Generated command sequences against a reference model: parked for the step 3 design. |
| §7 build order | Mostly accepted | Split as proposed. Harness fixtures come after the step 2 trials, which supply their content. |

**F6.** The review assumed that agents share a jail. Here each launch gets its own: `~/flakes/agents/launch-relay.nix` already
binds one launch's socket into that launch's jail only, and EVD-005 shows a mounted socket works in jpi. The isolation had no
release check, so checks were added, and step 2 tests it. Checking this found a gap the review did not name: unjailed
processes share one user and can open any launch's socket. DEC-001 and the briefs now say so.

**User's notes on the first draft.** A quiet reply to a reply is fine: an agent can check its inbox. Three sends is a starting
value to tune, set per session. The broker gets its own database user (CHR-005).

## Check of the revision against the review (2026-12-15)

Every finding had reached the brief. The new wake and attachment text left nine gaps. The user accepted the changes below, now
in `docs/brief-v0.1.md`.

| # | Gap | Ruling | Section |
|---|---|---|---|
| 1 | A nested session (`codex exec`) could replace the main attachment (F8) | Only the main session attaches. Harness wrappers hide the socket from nested sessions. | §4 |
| 2 | Failed and lost wakes could strand an idle recipient (F3) | Three attempts if there was no effect; never repeat `uncertain`; a hint stops blocking after 10 minutes | §6 |
| 3 | An idle sender was not told that its mail was stranded | One notice from postal, which wakes it | §6 |
| 4 | No status for an attempt in progress (F2) | `attempting`, which blocks a second attempt | §6 |
| 5 | Nothing cancelled the wake for mail already read (F2) | `unneeded` | §6 |
| 6 | The brief rejected late turn reports but stored no turn history (F7) | Any turn ID other than the current one resets the cap (user). Rejecting old IDs could stop a rewound or forked session from sending. | §6 |
| 7 | An unjailed adapter had no way to find its socket | The launcher wraps unjailed harnesses in `bwrap` (user's proposal): same fixed path, other sockets hidden | §3 |
| 8 | No owner for late registration (F11) | Open question for step 3 | §10 |
| 9 | Reply to a retired sender was undefined | Rejected whole; the agent uses `ack` | §5 |

**Wrapper trial.** `bwrap` 0.13.1 on the host, with dummy files in place of sockets. The launch's own directory was readable at
the fixed path. The others were hidden, also through a host process's `/proc/<pid>/root`. Unmounting the cover was refused. A
nested `bwrap` could hide the launch's own directory. The user's systemd manager was still reachable, so this is not a security
boundary. Losing `sudo` inside is accepted: it already fails there without a terminal (user).

**Chosen while drafting, not ruled on.** A stranded notice is quiet if the original message was quiet, so that one retirement
does not wake senders over group mail.

**Found while drafting.** The wrapper hides the admin socket, so an agent that starts new launches, as an orchestrator may,
cannot register them directly. Out of v0.1: the user starts the orchestrators in the primary use (user, 2026-12-15). A harness
that an agent starts gets no socket, so v0.1 need not tell a nested session from a new launch.

**Idea for later (user):** scope a child's access to a subfolder of its parent's socket directory. The child's mount shows only
that subfolder. Two consequences, inferred and not tested:
- The parent can open its children's sockets, so it can speak as them.
- A jail mounts its socket directory read-only, so something on the host must create the subfolder. A request on the parent's
  own socket could do that and register the child, without the admin socket.

## Second Astra review and close (2026-12-15)

Verdict: start building against this revision. The user locked the brief after the changes below. They replace rulings 1 (how the
socket is hidden) and 7 in the table above, and the rule for stranded notices under "Chosen while drafting".

| Finding | Ruling |
|---|---|
| The unjailed `bwrap` wrapper costs more than it gives | Dropped (user). The launcher sets `POSTAL_SOCKET`. Harness wrappers unset it for nested sessions, and the CLI refuses to run when it is set. |
| F12 an old adapter reconnects and becomes the newest | Accepted. Order of first connection decides, and survives a broker restart. Step 2 tests whether Codex reuses an old MCP server, which would break this rule. |
| F13 a wake result arrives after the mail was read | Accepted, with both tests |
| F14 quiet messages get replies that wake | Accepted for group and broadcast. A first reply to a quiet direct message still wakes: the sender may have gone idle waiting. Stranded notices follow the same rule. |
| F15 a turn-start report is not a notice | Accepted |
| F16 late registration | Accepted as a release check. The mechanism is for step 3. |
| Capability table as the exit from step 2 | Accepted (SL-002) |

**Build order.** Agent tools without wakes move forward to step 4, so that real harnesses are used early. Wakes and the send cap
become one step.

**For the step 3 design.** The launcher owns the per-launch directory and the broker owns the socket in it. The adapter tolerates
a missing socket. A registration file on the host, outside the mounted directory, would let the broker rebuild its registrations
at startup.

**For the step 5 design.** Model wakes as a pure function from state and event to new state and effects, separate from sockets, SQL
and harnesses. Test it with generated interleavings.

**Still to do elsewhere.** The proposed R1 and R9 text for zmux RFC-001, above, has not been applied.
