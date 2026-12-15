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
