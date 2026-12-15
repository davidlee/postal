**Setup.** As in the pi wake record: pi 1.10.0, `jpi`, launch pi-1, 2026-12-15, UTC.

| stall | marker | result |
|---|---|---|
| none | `dadff389` | In model request 1. The reply quoted it. |
| before | `328268fe` | pi waited 5 s, then the same. The plain turn that followed got no notice, as it should. |
| after | `55acd441` | Reported at 09:46:25.805, then 5 s more before the request went out. The reply quoted it. |

**Meaning.** DEC-002 holds, and pi gives more than it needs: "accepted" can mean "in a model request". Because pi sets no time limit,
the adapter must set its own, or a slow broker delays every turn.

**Supports:** pending-mail notice, pi: verified.
