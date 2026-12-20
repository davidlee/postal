# IMP-003: Index deliveries by message

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

`deliveries` has an index on `recipient` only. `status`, `follows` and the recipient of each stranded notice in an `inbox` look deliveries
up by `message`, under the broker's state lock, so PostgreSQL reads the whole table. This costs nothing noticeable while the mailbox is small. Nothing is ever deleted
from it. Found in SL-005, PHASE-05. A new migration can add `create index on deliveries (message)`.
