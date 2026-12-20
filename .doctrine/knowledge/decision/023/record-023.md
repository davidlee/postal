text: 64 KiB of UTF-8. role: 64 characters. summary: 200 characters. refs: 16 items of 200 characters. inbox answers at most 50 deliveries, oldest first. ack takes at most 100 IDs. Directory fields count characters, astral ones as one, as report-conversation does. An over-limit request is refused whole with the code too-long and the field name; nothing is cut silently. User decision, 2026-12-19.



**Correction (2026-12-19, drafting):** the error code is `field-too-long`, not `too-long`. `too-long` already means a line over 1 MiB and closes the connection (`broker/core/protocol.lisp:28`).



**Correction (2026-12-20, SL-005 design review RV-031; user: "dec-023 - yes"):** 50 bodies of 64 KiB do not fit the 1 MiB line (DEC-007). `inbox` answers the oldest pending deliveries, at most 50 and no more than fit in 960 KiB, with `more: true` when some were left out. One delivery always fits.