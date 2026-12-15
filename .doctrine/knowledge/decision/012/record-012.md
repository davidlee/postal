# The broker decides in a pure core, commits, then acts

Decided by the user, 2026-12-16, while the SL-003 design was drafted (inq-13, which the user raised).

```
input --> decide(state, input) --> facts + effects
          pure                      |       +-- after the commit: open a socket, reply, close, later wake
                                    +-- in the transaction: stored as rows
```

- **Layers.** The core is pure. The parts that do input and output (store, files, zmx, sockets) decide nothing and do not know each other. Only
  the top layer, the broker, knows them all.
- **One path for every change.** Files, zmx and sockets are the inputs. They are handled one at a time, behind the lock of DEC-011 (one
  transaction at a time).
- **Facts** have past-tense names, such as `launch-registered`. **Effects** are returned as data and carried out after the commit. The core also
  returns the new in-memory state, such as attachments, so that no rule lives outside it.

**Towards the v0.2 journal.** Brief v0.2 section 5 plans an event journal with named streams and replay, appended in the same transaction as the
rows, while the rows still govern. Facts therefore carry every new value and concern one launch each, so that they can become its events. v0.1
stores no events.
