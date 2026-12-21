# RSK-003: A failed check in the database writes mail text to the log

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

The log keeps no mail text (SL-005 design, section 3). `fact-line` writes only sizes, but a failed request is logged with the text of its
condition (`log-failed-request`, `condition-text`). When a check of the table `messages` fails, PostgreSQL's text has the row:
`DETAIL: Failing row contains (..., zebra quagga, ...)`.

Seen on 2026-12-20 by making `insert-message` write a wrong row. No request that reaches this is known: the broker checks every field
before it writes, and a half surrogate pair or U+0000 is refused earlier. It takes a fault in the broker.

A fix: log a database error without its detail, or only the detail of errors that name no row.

**Closed 2026-12-21, resolved fixed.** SL-006 PHASE-02 (`bc67eff`): `condition-text` now prints only a database error's code and
message, never its detail, context or query. `broker/t/condition-text-test.lisp` covers that no mail text reaches the log.
