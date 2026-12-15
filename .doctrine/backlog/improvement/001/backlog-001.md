# Real launchers register launches with postal

The launchers in `~/flakes/agents` and zmux must register each launch with the broker, set `POSTAL_SOCKET`, mount the launch's socket
directory in its jail, and retire the launch when it ends. Today they do none of this.

SL-003 (launches and attachments) decides how, and tests it with stub harnesses. Step 4 of the v0.1 build order (mailbox, CLI and agent
tools) needs this first, because it runs in the real harnesses. The brief's build order did not name it. The user made it separate work
on 2026-12-16.
