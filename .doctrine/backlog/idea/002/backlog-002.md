# IDE-002: The broker owns a rally between two agents, with an optional referee that decides whose turn it is and when it ends

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

**Origin:** 2026-12-22, from ISS-005. The human wants an adversarial review between two agents to keep going until the review ends, with no human nudging.

## Problem

Q16 (`docs/brief-full.md:250`) makes a reply to a reply quiet. That brake is right for ordinary mail: two agents can't wake each other forever. A review is a loop the human asked for, with a defined end, and the brake stalls it (ISS-005). Agents then have to notice `wake: quiet` and resend, which is exactly what failed at 11:22.

## Shape

The **broker owns the rally**: its parties, whose turn it is, the round count and when it ends. An optional **referee** owns the score: whose turn it is and whether the rally is over.

```
           postal broker                       referee adapter              doctrine
 ┌──────────────────────────────┐   ask    ┌─────────────────────┐  exec  ┌──────────────────┐
 │ rally R                      │ ───────▶ │ doctrine-rv         │ ─────▶ │ doctrine show    │
 │  parties (bound at open)     │          │ in:  ref=RV-037     │        │  RV-037 --json   │
 │  referee: doctrine-rv RV-037 │ ◀─────── │ out: {turn, over,   │ ◀───── │                  │
 │  rounds 7/20                 │  answer  │       parties}      │        └──────────────────┘
 └──────────────────────────────┘          └─────────────────────┘
```

- **Asked at each turn end** of a party; the broker already sees turn starts, and the Stop hook gives the end. Three outcomes:
  - the rally is over → the broker closes it;
  - the turn belongs to the other party → wake it, even with no mail waiting;
  - the turn is still this party's → it dropped the ball → wake it again with a nudge, up to a limit.
- **Inside a rally, the referee decides who is woken, not the type of message.** The reply/quiet rule doesn't apply. The ISS-005 stall can't happen.
- **With no referee**, the turn passes on each message in the thread. The rally ends on a closing message, the human stopping it, or the round limit.
- **Round limit always applies.** Default 20 round trips (agreed with the human, 2026-12-22); the opener may ask for fewer. It stops a rally whose parties never agree.
- **Any agent may open a rally**, bounded by the limit and visible in `postal status` (agreed with the human, 2026-12-22).

## Referee contract

- **The referee is a command, not code loaded into the broker.** The human's config defines it. It runs in the rally's project directory, with a timeout, and prints JSON: `{turn: <role>|null, over: bool, parties: {<role>: <agent name>}}`. Separate process, any language, and postal never depends on doctrine.
- **Agents pick referees by name, never by command:** a kind from the config (`doctrine-rv`) and a reference (`RV-037`). An agent-supplied command would let any agent run code on the host.
- **The broker binds parties at open.** It looks up the referee's names to live launches, fixes them for the rally's life, and refuses to open on a mismatch. Two reasons: names are reused after a launch retires, and the ledger can name the wrong session. RV-037 records `responder = orrery.54` when the responder was postal.15: the ISS-004 identity leak written into the ledger.
- **Pull, not push.** Doctrine has no hook after a review action, and adding one would couple it to postal. Asking at each turn end is enough.

## Doctrine adapter

`doctrine show RV-NNN --json` already carries all of it, so doctrine needs no change:

```
doctrine show "$ref" --json | jq '.review | {turn: (if .awaiting == "none" then null else .awaiting end),
  over: .concluded, parties: {raiser, responder}}'
```

How `awaiting` is worked out (`~/dev/doctrine/src/review_ledger/derive.rs:56`): any open or contested finding → `responder`; else any answered → `raiser`; else not concluded → `raiser` (who must conclude); else `none`. So the rally ends exactly when the raiser concludes the review. When both parties have work, `responder` comes first, which is fine for waking.

Risk: these JSON fields are a declared read shape (doctrine SPEC-032 § Read surface) but not a declared external contract. Doctrine backlog item filed to mark them as one.

## Relations

- Fixes ISS-005 for rallies. ISS-005's clearer reply-result text still helps ordinary mail.
- Gives IDE-001 (operator) an exact stall signal: "party X holds the turn and has gone idle".
- Depends on ISS-004 being fixed, or on the binding check above, for the referee's names to be trustworthy.
