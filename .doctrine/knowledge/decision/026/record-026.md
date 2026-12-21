The user agreed on 2026-12-21, in the SL-006 design (inq-2 and inq-3).

- A send stores the wake as `waiting` in its own transaction and does nothing more about it.
- The check visits each live launch once a second. There `decide` settles everything about its wakes: what is due, the outstanding hint, time limits, retries, and what a restart left behind. It stores `attempting` and commits before the adapter is contacted.
- The effect puts the line in the connection's outbox and signals the connection's pipe. It never waits. The connection's own thread waits on its socket and its pipe, and writes the line. So only the owner still reads, writes and closes a descriptor.
- The adapter's result arrives as a line and takes the same path as a request.

**Cost.** A wake starts up to a second late. A send could trigger the check early, without a change to the rules.

**Evidence.** SBCL's `wait-until-fd-usable` takes one descriptor. `poll` through `alien-funcall` took two in a trial: 200 of 200 rounds woke on the right one. The garbage collector interrupts it with EINTR, so it must be repeated (SL-006 notes).