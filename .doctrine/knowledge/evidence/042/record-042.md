# EVD-042: pi 1.10.0 keeps details on a message that before_agent_start returns, in turns started by a prompt and by sendMessage; details do not reach the model

**Setup.** 2026-12-21, on the host `Sleipnir`, SL-006 PHASE-01. pi 1.10.0, `llm-gateway/deepseek-flash`, `--thinking off`, with `-ne -e spikes/pi/postal-probe.ts`,
one interactive session in zmx. Confinement: a copy of the jail script that `jpi` runs, with an empty jail home and the mounts of SL-002's probes. The stub
broker `spikes/broker.ts` said whether mail was waiting. The probe gave every notice the same words, those of design §7 for one message, with a new UUID in
`details: {turn}`.

**Observed**, in this order. "Notices" are the ones in `event.messages` of `context`; A, B and C are the three UUIDs.

| turn | started by | notice returned | `details.turn` of the notices in `context` | in the provider payload |
|---|---|---|---|---|
| 1 | a prompt | A | A | the words once, no UUID |
| 2 | `sendMessage` with `triggerTurn`, idle | B | A, B | the words twice, no UUID |
| 3 | a prompt | none | A, B | the words twice, no UUID |
| 4 | a prompt, with a tool call | C | A, B, C, before both model requests | the words three times, no UUID |

- The probe looked for the current turn's UUID in `details`. It found it before the first model request of turns 1, 2 and 4, and found nothing in turn 3, whose
  messages still held two notices with the same words.
- `before_agent_start` says `messageType: "user"` for a prompt and `"custom"` for `sendMessage`.

**Does `details` reach the model?** No. The probe searched the JSON of `event.payload` in `before_provider_request`, pi's last hook before the request is sent. The
notices' words were in it each time; none of the UUIDs were, and neither was a key `details`. pi's `docs/message-types.md` says the same.

**Not shown.** One session. The payload was read in pi, not at the provider. Another extension that changes the messages, `/resume`, compaction, an abort and a wake during a
turn were not run.

**Supports:** SL-006 PHASE-01/EX-1; design §7, "pi's extension".
