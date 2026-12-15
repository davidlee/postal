# Notes SL-003: Launches and attachments

Durable per-slice scratchpad — tracked in git. The place to lift anything from a
disposable phase sheet (`.doctrine/state/.../phase-NN.md`) that must survive
`rm -rf` before the slice close-out audit harvests it.

## Harvest
<!-- single-copy: updated in place each harvest; ids only, never restated content -->
fresh-as-of: <yyyy-mm-dd> · <PHASE-NN | stage> · <head-commit>

### Produced

### Learned

### Open

## 2026-12-16: scoped

**User's rulings:**
- A normal slice: research, design, plan and phases. This differs from SL-001 and SL-002, which had no formal plan.
- Registration by the real launchers is separate work (IMP-001), after this slice and before step 4.
- A request with no conversation ID: not settled. The user leans towards failing loudly, and will rule on it in the design. The scope has
  the evidence and a proposal.

**Adapter choice:** the SL-002 evidence answers it (scope, "Choosing between live adapters"). The user has not objected to keeping the rule
inside the broker.

## 2026-12-16: research round

`research/research.md` (local, gitignored). What the design must deal with:

- **Late registration:** the jail launcher replaces itself with `bwrap`, so a record of the launch must outlive it. It can create and mount
  the launch's directory while the broker is down, and the broker opens the socket in it later (EVD-012).
- **Retirement:** poll `zmx list` (4 ms). zmx has no events. A failed call retires nothing.
- **A session can hold a shell** that runs several harnesses in turn. The brief's definition of a launch does not cover that. The user rules.
- **Listen backlog:** 16 refused half of 50 simultaneous clients with `EAGAIN`; 128 served them all.

## 2026-12-16: design run, first answers

- The user confirmed the binding rules, the ten questions and the overall shape, and chose one launch per zmx session instance (DEC-005).
- At revision 13 the run recorded `design-accepted` by an agent's mistake. The user has accepted no design. The user says that it goes stale
  by itself (2026-12-16).
- **A hung session is not a gone one** (zmx 1.0.2, scratch `ZMX_DIR`, session process stopped with SIGSTOP). `zmx list` waits 1 s, exits 0 and
  shows `name=b.1 err=Timeout status=unreachable`, with no pid or created. An ended session is absent. So a launch has gone only if a
  successful list lacks its name, or shows the name with another pid or created.
- **The wrong zmx directory looks like "everything has gone"**: an empty one gives "no sessions found" and exit 0. The broker must list the
  same directory that the launch was started in.

## 2026-12-16: can an agent misuse the registration files? (inq-11, raised by the user)

Tested with a scratch directory laid out as in DEC-006:

| Who | Registration files | Own launch directory |
|---|---|---|
| Jailed (plain `bwrap` with the directory mounted read-only) | Not visible | Cannot delete, move, replace or chmod the socket, or add a link |
| Unjailed Codex in its `workspace-write` sandbox | Can read, cannot write | The same. **It can write to `/tmp`.** |
| Any other unjailed process | Can write: it runs as the same user. Brief §3 already accepts this. | The same |

`jail-scan.nix` already names the whole runtime directory among the paths that it checks for (lines 135 to 137; read, not run).

## 2026-12-16: all design questions answered

DEC-005 to DEC-011. Tests (inq-10): shared protocol examples, mostly unit tests and few end-to-end tests. JSON Schema stays in reserve (user).
The gate takes 3 s today, run as `nix develop -c just gate`. Outside the dev shell it fails, because `biome` is missing.

## 2026-12-16: for the draft

**Status.** The user has been asked whether the answers are enough to start drafting (`sufficiency-accepted`), and has not answered. Ask again.

**Proposed sections:** overview and boundaries; launch lifecycle and files; protocol; broker structure and tables; TypeScript client library;
tests and code impact. Show the first two to the user before the rest. One outside review follows, then a plan with phases.

**Ideas not yet shown to the user. They are proposals, not decisions:**

- The registration file holds a random run ID, so that starting the same harness again in one session still counts as a new registration and
  clears the conversation.
- The registration file names the launcher's zmx directory, and the broker lists that one. Otherwise a mismatch looks as if every launch had gone.
- The broker derives the launch ID from the file name and checks it, instead of trusting the file's content.
- `hello` says whether the adapter's wakes need a conversation ID (DEC-010).
- Listen backlog 128. An adapter retries on `EAGAIN`, as on a missing socket.
- How to run the broker as a user service is not designed. Daily use starts at step 4, with CHR-005.

**Brief v0.1 sentences to change:**

- §3: the launcher registers, repeats and retires through the admin socket (DEC-006).
- §4: harness and confinement last for the launch (DEC-005). "The launcher closes it" ends a launch (DEC-006). A request with no ID counts as
  the current conversation's (DEC-008).
- §4: Codex wakes before the first prompt stay `waiting` (DEC-010; perhaps §6).
- §7: wake dispatch mentions LISTEN/NOTIFY. With one process and one connection (DEC-011), check whether it is still needed.
- §9: IMP-001 comes between steps 3 and 4. §10: the three "Step 3 design" rows.

**To check:** whether pi's extension can put its conversation ID on a tool call. Not tested.

**Sharp edge in `doctrine design apply`:** a top-level `acceptance` records `design-accepted`. When disposing a question, put `acceptance` inside
`dispose` for a new record, and leave it out otherwise. In one batch, a node cannot need another that sorts after it as text (`inq-10` before
`inq-9`).

## Harvest
<!-- single-copy: updated in place each harvest; ids only, never restated content -->
fresh-as-of: 2026-12-16 · design run at `inquiring`, all questions answered · the commit that adds this line

### Produced
- Scope `slice-003.md`. Research round `research/research.md` (local).
- DEC-005 to DEC-011. IMP-001.

### Learned
- In the research file, and in the sections above on the design run and on misuse of the files.

### Open
- `sufficiency-accepted`: waiting for the user.
- The proposals and the pi check in "For the draft" above.
- IMP-001 (real launchers), before step 4. CHR-005 (database role), for step 4. CHR-006 (logout), the user's.
