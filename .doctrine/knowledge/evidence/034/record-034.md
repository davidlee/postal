**Setup.** 2026-12-20, on the host `Sleipnir`, in SL-005 PHASE-01. pi 1.10.0, `llm-gateway/deepseek-flash`, in the bwrap jail of `jpi` with an empty jail home, driven over `--mode rpc` with
`-ne -e <probe extension>`.

**Observed: registration and call.** Five tools were registered from the extension's factory, and the agent called each.

| case | what the tool did | what the model got |
|---|---|---|
| plain JSON Schema (`type: "object"`, `properties`, `required`, `additionalProperties: false`; also `maxLength`, `minimum`, `maxItems`, `type: ["string", "null"]`) | returned `{content: [{type: "text", text}], details}` | the text, not an error |
| the same schema, result without `details` | returned `{content}` only | the text, not an error |
| `Type.Object(...)` from `typebox` | `details: undefined` | the text, not an error |
| returned error | `{content, isError: true, details: {code}}` | an error result with the text; `details` kept |
| thrown error | `throw new Error("not-sent: ...")` | an error result whose text is exactly the message; `details` is `{}` |
| a call without the required `text` | `execute` did not run | an error result: `Validation failed for tool "probe_plain":` with `- text: missing` and the received arguments |

`execute(toolCallId, params, signal, onUpdate, ctx)` got a string, the parameters, an object, a function and an object. The session ID from
its `ctx` was the one `get_state` reported, at start, after `new_session`, and after `switch_session` back to the first session.

**Observed: session events.** Each change fired these, in this order, and nothing else of the five events watched:

| change | events |
|---|---|
| start | `session_start` with `reason: "startup"` |
| `new_session` | `session_before_switch`, `session_shutdown` (`new`), `session_start` (`new`) |
| `clone` and `fork` | `session_before_fork` (`position` is `at` or `before`), `session_shutdown` (`fork`), `session_start` (`fork`) |
| `switch_session` | `session_before_switch`, `session_shutdown` (`resume`), `session_start` (`resume`) |
| exit | `session_shutdown` (`quit`) |

`session_start` has `previousSessionFile` after a switch, and its `ctx` already has the new ID. `session_shutdown` still has the old ID. So
`session_start` alone covers conversation reports. The extension's factory ran again for each session, in the same module instance: a counter on
`globalThis` that the module body raises stayed at 1. A `ctx` kept from the first tool call threw "This extension ctx is stale after session
replacement or reload" in every later `session_start`.

**Not shown.** The limits in the schema (`maxLength` and so on) were accepted at registration; only a missing field was tested at a call. The TUI's
`/new`, `/resume` and `/fork` were not run here; EVD-015 has their `session_start`. `/reload` was not run. The run used `-e`, not an installed
package.

**Supports:** SL-005 PHASE-01/EX-1; confirms by experiment what EVD-031 read in the docs.
