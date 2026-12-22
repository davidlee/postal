# IMP-005: too-many-connections text says 'a launch' on the human and admin sockets

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

`refuse-connection` (`broker/socket-server.lisp`) answers the 65th connection with "a launch can have 64 connections", also on
`human.sock` and `admin.sock` (SL-007 PHASE-05). PHASE-15 kept the text deliberately (VA-1, no behaviour change). Word it per owner.
Found by the Opus review of PHASE-05.
