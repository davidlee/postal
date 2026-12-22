# RSK-005: Broker does not check an existing runtime directory's owner and mode

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Found by the Opus trust-boundary review of SL-007 PHASE-05. `create-runtime-directories` (`broker/runtime-files.lisp`) makes the
runtime directory 0700 but does not check an existing one's owner or mode. `listen-in`'s second `chmod path #o600`
(`broker/socket-server.lisp`) follows a link, so someone with write access to the runtime directory could swap the socket file
for a link between `bind` and `chmod` and have the broker chmod the link's target. Pre-existing; applies to launch sockets and to
`human.sock`/`admin.sock`. Fix: refuse to start when an existing runtime directory is not owned by the user or not 0700.
