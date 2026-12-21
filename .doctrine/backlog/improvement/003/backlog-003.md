# IMP-003: Index deliveries by message

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

`deliveries` has an index on `recipient` only. `status`, `follows` and the recipient of each stranded notice in an `inbox` look deliveries
up by `message`, under the broker's state lock, so PostgreSQL reads the whole table. This costs nothing noticeable while the mailbox is small. Nothing is ever deleted
from it. Found in SL-005, PHASE-05. A new migration can add `create index on deliveries (message)`.

**Done 2026-12-22.** Migration `0004-deliveries-by-message.sql`. A test checks that a lookup by message can use the index. Taking the migration back is in
`docs/install.md`, step 7; both directions were run on a restored backup of the live database. It takes effect when the broker is next upgraded.
