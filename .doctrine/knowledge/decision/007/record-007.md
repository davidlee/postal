# The socket protocol is JSON lines, and additions do not change its version

Decided by the user, 2026-12-16, in the SL-003 design (inq-6).

| Part | Rule |
|---|---|
| Format | One JSON object per line, in UTF-8 |
| Start | The client sends `hello` with the protocol version, its role, a random instance ID and its start time, within 5 s |
| Matching | Every request has an ID, and its reply repeats it |
| Line limit | 1 MiB, checked while reading |
| Bad input | An unknown message type or field gets an error reply. Broken JSON or an oversized line gets an error, and the connection closes. |
| Wake timeout | 30 s, then `uncertain` |

**Versions.** New optional fields and message types keep the version. The broker is always upgraded first, and adapters ignore fields they do
not know. A breaking change raises the version, and older adapters are then refused with a clear error.
