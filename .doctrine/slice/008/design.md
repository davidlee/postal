<!-- doctrine:section sec-1 -->
## 1. What this slice builds, and where it stops

Today two agents running a back-and-forth, such as an adversarial review, stall: the second reply in an exchange is quiet (Q16), and
nothing wakes an agent that has no mail. ISS-005 records a 4½-minute stall on RV-037, ended by the human typing into both panes.

After this slice an agent can open a **rally** with one other agent. The broker stores the rally and knows whose turn it is. When the
turn passes, the broker wakes the new holder, even if it has no mail. When the holder tries to stop while it still holds the turn, its
end-of-turn hook refuses, and the agent carries on. The rally ends when its referee says it is over, when a party closes it, when the
human stops it, at its round limit, or when a party's session ends.

Postal carries a rally to its end unattended: it passes the turn, wakes the holder, refuses its stop and nudges it. Whether a woken
party acts on its turn is the party's own call. An agent acts on the authority its user gave it, never on a peer's text or on postal's
words. In the real run with a referee, each party asked its user once before acting (PHASE-15, variance C-539); IDE-004 owns how a
user can grant that authority in advance. The trial rally without a referee needed no such input (PHASE-18).

A **referee** is an optional program, defined by the human and chosen by agents by name, that the broker asks whose turn it is. The first
referee, `doctrine-rv`, reads a doctrine review ledger (RV): the rally then ends when nothing in the review is outstanding. A rally with
no referee passes the turn on each message from the holder.

```mermaid
flowchart LR
  subgraph launches["two launches (maybe jailed)"]
    a["party A<br/>adapter + hooks"]
    b["party B<br/>adapter + hooks"]
  end
  subgraph broker["broker"]
    path["change path<br/>(one transaction)"]
    rally["core/rally.lisp<br/>(pure)"]
    runner["referee run<br/>(own thread)"]
    check["1 s check loop"]
  end
  ref["referee command<br/>e.g. postal-referee-doctrine-rv"]
  doctrine["doctrine show --json"]
  db[("PostgreSQL")]
  human["postal (CLI)"]
  a -- "rally-open, send, stop-check" --> path
  b -- "send, stop-check" --> path
  human -- "rally stop, rally show, tail" --> path
  path --> rally
  path --> db
  path -- ":ask-referee, after commit" --> runner
  runner -- "argv: path, reference" --> ref --> doctrine
  runner -- "referee-answered (input)" --> path
  check -- "rally tick (input)" --> path
  path -- "turn notice = delivery + wake row" --> db
```

The diagram shows who calls whom. Every change, whatever starts it, goes through the one change path (DEC-012): requests from parties
and the human, a referee's answer, and the check loop's tick. The referee runs only after a change has committed, on its own thread,
and its answer comes back as a new input (DEC-048), so no request waits on it (ADR-001). A turn notice is an ordinary delivery with a
wake row, so the existing wake machinery wakes the holder (DEC-051); the rally code adds no wake path.

Words that the rest uses:

| Word | Meaning |
|---|---|
| Rally | A broker-owned exchange between exactly two live launches, the **parties**. One row of the new table `rallies`. |
| Opener | The party whose launch socket the `rally-open` request arrived on (DEC-043). |
| Holder | The party whose turn it is. A rally that is binding has none. |
| Turn pass | The holder changing. Without a referee: the holder's message to the other party. With one: an answer that names the other party. |
| Round | Two turn passes. The limit counts rounds (DEC-044): 20 by default, lower if the opener asks. |
| Hold | The time from a turn pass to the next one. Stop refusals and nudges are counted per hold. |
| Referee | A command registered as `POSTAL_REFEREE_<NAME>` (DEC-054), run with its reference as the only argument, printing `{turn, over, parties}`. |
| Reference | The referee's subject, such as `RV-037`. Checked against a fixed grammar (DEC-062). |
| Role label | The referee's name for a party, such as `raiser`. The opener binds each party to one at open (DEC-049). |
| Turn notice | A sender-less broker message to the new holder, with a wake row (DEC-051). A **nudge** is a turn notice sent again to a holder that dropped the ball (DEC-059). |
| Rally notice | A sender-less, quiet broker message about a rally's outcome: the opener's binding result, and every party's end notice (DEC-049, DEC-052). |
| Stop guard | The end-of-turn hook in each harness: Claude and Codex `Stop`, pi `agent_before_settle`. It asks the broker `stop-check` (DEC-058). |

**Decisions that this design rests on**, all accepted by the user:

| Decision | Effect here |
|---|---|
| DEC-043 | Any registered agent may open a rally (§2, §4). |
| DEC-044 | The round limit: 20, the opener may lower it (§2). |
| DEC-045 | SL-007 lands first; this design builds on its code: the human socket, `tail`, and the notifier's process routine (§3, §5, §8). |
| DEC-046 | Rallies cross the jail boundary downwards only (§4). |
| DEC-047, DEC-054 | Referees are commands the human registers by name, as env vars holding an absolute path (§5). |
| DEC-048 | The referee is asked after rally activity and on a 60 s timer, as an effect; its answer is an input (§4, §5). |
| DEC-049 | Two-step open; role labels bound at open (§2, §4). |
| DEC-050 | Mail between the parties of an open rally is rally mail; a launch is in at most one live rally (§2, §4). |
| DEC-051 | Turn notices are deliveries on the existing wake path; their words are self-sufficient (§4). |
| DEC-052 | `rally-close` for parties, `rally stop` for the human; quiet end notices; the opener holds the first turn without a referee (§2, §6). |
| DEC-053 | Referee faults hold the turn; three in a row end the rally as faulted (§2, §5). |
| DEC-055 | The referee runs in the opener's worktree; a referee rally across worktrees or jj workspaces is refused; the launcher learns jj workspaces (§5, §9). |
| DEC-056 | `doctrine-rv` maps `awaiting` alone (§5). |
| DEC-057 | The message that passes the turn is free of the send cap (§4). |
| DEC-058 | The stop guard polls `stop-check` within one stop attempt, which asks the referee once; at most three refusals per hold (§7). |
| DEC-059 | Dropped ball, measured from the latest turn notice: an unseen notice after 5 min, or an engaged holder silent for 30 min; two nudges, then stalled for the rest of the hold; an interrupt pauses (§2, §4). |
| DEC-060 | No context threshold; status shows each party's time since its last turn start (§8). |
| DEC-061 | A retired party ends the rally as party-gone; a restart asks every live rally's referee again (§2, §5). |
| DEC-062 | Reference and role-label grammar; a referee only reads (§5). |
| DEC-063 | The surface: three agent tools, two hook requests, two human commands, tail events (§6, §8). |

Older rules that bind it: ADR-001 (identity from the socket; a request never waits on a client, an agent, a wake or a child),
ADR-002 (Lisp broker, TypeScript clients and adapter, no third language), CON-001 (no reliance on an end-of-turn event alone),
POL-001 (the gate under 30 s), DEC-007 and DEC-022 (additions keep protocol version 1, with examples), DEC-011 and DEC-012 (one state
lock; decide in a pure core, commit, then act), DEC-021 and DEC-036 (requests replay by ID), DEC-026 to DEC-028 (wakes per delivery;
the 10-minute hold), DEC-029, DEC-030 and DEC-042 (the send cap), DEC-032 (wake and notice text is fixed broker words, never peer
text), DEC-038 (socket and request table), DEC-039 (short IDs for the human), DEC-040 (tail), RSK-001 (jail exposure, amended for
rallies), RSK-004 (cost of late wakes).

**Left out.** Rallies of more than two parties or across projects. Ordinary mail: Q16 stays, and ISS-005's reply-result text ships
separately. Push from doctrine. A context threshold (IMP-006). A config file for referees (IDE-003). The operator agent (IDE-001), which
can use a stalled rally as its signal. Changes to doctrine (IMP-538). Debouncing the turn handover: the early handover in a doctrine
review is accepted until the real run shows how it behaves (DEC-056).

<!-- doctrine:section sec-2 -->
## 2. The rally and its states

A rally is in one of five states. `ended` is final and carries a reason. The diagram shows every state and the kinds of transition;
the table after it is the full rule, and its order matters: the first row that matches applies.

```mermaid
stateDiagram-v2
  [*] --> binding: open, with referee
  [*] --> open: open, no referee
  binding --> open: answer binds the labels
  binding --> ended: refused / closed / stopped / faulted / party-gone
  open --> open: turn pass · nudge
  open --> paused: holder interrupted
  open --> stalled: dropped after 2 nudges
  paused --> open: holder's turn start · turn pass
  stalled --> open: turn pass
  open --> ended: over / limit / closed / stopped / faulted / party-gone
  paused --> ended: over / limit / closed / stopped / faulted / party-gone
  stalled --> ended: over / limit / closed / stopped / faulted / party-gone
  ended --> [*]
```

A **live** rally is one in `binding`, `open`, `paused` or `stalled`. A launch is a party to at most one live rally (DEC-050), so every
rally question about a launch, such as `stop-check`, has at most one rally to answer for.

### Transitions

`H` is the holder; `O` is the other party. **Rally activity** marks the referee to be asked (DEC-048). It is a rally message, an
acknowledgement or a `report-turn` from either party, or the **first** `stop-check` of a stop attempt; the later polls of the same attempt
only read (§7).

| # | In state | When | Then |
|---|---|---|---|
| 1 | any live | a party's launch retires, or a new run starts in it | `ended` (party-gone) |
| 2 | any live | the human's `rally-stop` | `ended` (stopped) |
| 3 | any live | a party's `rally-close` | `ended` (closed); its `text`, if any, is a final quiet message that passes no turn |
| 4 | any live | the third fault in a row (DEC-053) | `ended` (faulted) |
| 5 | binding | an answer with `over: true` | `ended` (refused, `already-over`) |
| 6 | binding | an answer whose `parties` are not the two bound labels | `ended` (refused, `roles-differ`) |
| 7 | binding | a good answer | `open`; `H` from the answer's `turn`; turn notice to `H`; rally notice of the outcome to the opener |
| 8 | open, paused, stalled | an answer with `over: true` | `ended` (over) |
| 9 | open, paused, stalled | a pass that completes round `limit` | `ended` (limit) |
| 10 | open, paused, stalled | a turn pass | `open`; new hold for `O`; turn notice to `O`; the old holder's pending turn notice is acknowledged |
| 11 | open | `H`'s interrupt report, from its current run and turn (§7) | `paused`; the pending notice's waiting wake stands down |
| 12 | paused | `H`'s turn start | `open` |
| 13 | open | the ball is dropped, and the hold has had fewer than 2 nudges, the last at least 5 min ago | nudge to `H` |
| 14 | open | the ball is dropped, and the hold has had 2 nudges | `stalled`; rally notice to the human |
| 15 | any | anything else | unchanged |

Every transition to `ended` clears the holder and the hold, gives each party a quiet rally notice saying how it ended (DEC-052), and
settles any turn notice still pending (acknowledged, its wake unneeded), so an ended rally leaves nothing that can wake. A refused rally gives its notice to the opener only: the other party
was never told of it (DEC-049). Any other end while binding gives both parties their quiet end notice, so the other party's first word
of the rally can be that notice; whether it should is ISS-012's question.

A turn pass happens in two ways. Without a referee: `H` sends a message to `O` (DEC-057 makes it free of the cap). With a referee: an
answer names `O`'s label. An answer that names `H` again is not a pass; nor is a message from `O`, or a second message from `H` in
the same hold. A referee's answer may pass the turn while the rally is paused or stalled, because the turn belongs to the referee's
system, not to the old holder's attention (rule 10).

**A stall lasts for the rest of its hold.** Only a turn pass (a new hold, with fresh budgets) or an end leaves it. The holder may still
work and pass the turn in the ordinary way, and the human may stop the rally; but no act of the holder that does not pass the turn
restarts the nudge or refusal budget of the hold it has spent. A pause keeps its hold's spent counts too: leaving it (rule 12) resumes
the same hold.

**Mail while binding is ordinary mail.** A binding rally reserves its two launches, so neither can open another rally, but the rally
rules for mail (DEC-050: no wake by type, the turn decides) start only when it becomes open. Mail sent during binding keeps the ordinary
rules, Q16 included, and a refused rally leaves nothing to reconcile.

### What each state means for the parties

| State | Holder | `stop-check` (DEC-058) | Nudges | Counts toward the limit |
|---|---|---|---|---|
| binding | none | `hold: false` for both | no | no |
| open | `H` | `H`: refuse, at most 3 times per hold; `O`: `hold: false` | yes | each turn pass |
| paused | `H` | `hold: false` for both: an interrupt means the human took over | no | — |
| stalled | `H` | `hold: false` for both: the guard has given up for this hold | no | — |
| ended | none | `hold: false` | no | — |

### The dropped ball

Each condition is measured from `N`, the latest turn notice to `H` in this hold. The opener's first hold in a rally without a referee
has no notice: there `N` is the open itself, counted as seen, because the opener is in a turn when it opens. A nudge is a new turn notice, so it becomes `N`: every
condition starts again from it, and a nudge gets its full time to work before the next nudge or a stall. `H` has dropped the ball in an
open rally when any of these holds (DEC-059):

- **a.** Since `N`, a stop attempt by `H` ended in `hold: false` while `H` held the turn: its refusal bound was spent, or its 3 s
  deadline passed with the referee's check still pending (§7).
- **b.** `N` is unseen, and `H` has started no turn since `N`, for 5 min after `N`.
- **c.** `H` is engaged with `N`, that is, `N` was seen (shown by `inbox` or the turn-start reads, or acknowledged) or `H` has started a
  turn since `N`; and `H` has done nothing (rally message, `report-turn`, stop attempt) for 30 min since the later of `N` and its last such
  act.

**b** and **c** between them cover every state of `N`: unseen and unanswered, or engaged. A hook that fails sends nothing, so a holder
that saw its notice mid-turn and then stopped with a broken hook is caught by **c**. Condition **a** is known when the stop attempt ends;
**b** and **c** are found by the check loop's tick (§4). An interrupt (Esc) reports itself and pauses the rally instead (rule 11): nudging
a session whose human pressed Esc would fight the human, and Codex starts no turn after Esc until the user acts (EVD-001).

### Invariants

- A live rally has two parties, both live launches, each in the run it had at open. A retirement or new run ends it in the same
  transaction (rule 1).
- A launch is a party to at most one live rally.
- `open`, `paused` and `stalled` have exactly one holder; `binding` and `ended` have none.
- At most one turn notice per rally is pending, and only for `H`.
- Each party's role label is fixed at open for a rally with a referee, and absent without one.
- Nudge and refusal counts belong to a hold: they reset only at a turn pass.
- The pass count only grows, and the rally ends in the transaction where it reaches `2 × limit`.
- `ended` is final: no request or answer changes an ended rally, and a late referee answer for it is dropped.

<!-- doctrine:section sec-3 -->
## 3. Storage

One migration, `broker/migrations/0006-rallies.sql`, after SL-007's `0005-human.sql`. It adds three tables, widens `messages`, and gives
`launches` the time of its last turn start. Settling a superseded notice reuses the existing `:mail-seen` and `:wakes-changed` facts.

```mermaid
erDiagram
  rallies ||--|{ rally_parties : "has two"
  launches ||--o{ rally_parties : "is party to"
  rallies ||--o{ messages : "rally mail and notices"
  messages ||--|{ deliveries : ""
  deliveries ||--o| wakes : "turn notice: one wake row"
  rallies }o--o| deliveries : "notice = latest turn notice"
```

The diagram shows only what is new or newly linked: a rally owns its two party rows; rally mail and both kinds of rally notice point to
their rally; the rally points to the delivery of its latest turn notice, which carries the wake row that wakes the holder.

### `rallies`

```sql
create table rallies (
  id                  uuid primary key,                       -- minted before decide, like message IDs
  opened_at           timestamptz not null default now(),
  state               text not null check (state in ('binding', 'open', 'paused', 'stalled', 'ended')),
  referee             text,                                   -- registry name (DEC-054); null: no referee
  reference           text,                                   -- e.g. 'RV-037' (DEC-062)
  worktree            text,                                   -- where the referee runs (DEC-055); null without one
  project             text not null,                          -- both parties' project at open; fixed: views and tail filters use it
  round_limit         integer not null check (round_limit >= 1),   -- the opener's ceiling of 20 is the core's (DEC-044)
  passes              integer not null default 0,             -- turn passes; ended at 2 * round_limit
  holder              text references launches (id),
  -- the hold: reset at each turn pass (§2)
  hold_started_at     timestamptz,
  notice              uuid references deliveries (id),        -- N: the latest turn notice to the holder
  notice_at           timestamptz,                            -- N's time; the open itself for a first hold with no notice (§2)
  stop_allowed_at     timestamptz,                            -- a stop attempt of the holder resolved hold:false
  refusals            integer not null default 0,             -- DEC-058, per hold
  nudges              integer not null default 0,             -- DEC-059, per hold
  -- the referee: generations order runs (DEC-058); runs in flight are memory only (DEC-061)
  asked_generation    bigint not null default 0,
  answered_generation bigint not null default 0,
  answered_at         timestamptz,                            -- last answer or fault: the 60 s timer (DEC-048)
  ask_again           boolean not null default false,         -- activity during a run (DEC-048)
  faults              integer not null default 0,             -- consecutive (DEC-053)
  fault               text,                                   -- last fault code, for status
  ended_at            timestamptz,
  end_reason          text check (end_reason in
                        ('closed', 'stopped', 'over', 'limit', 'faulted', 'refused', 'party-gone')),
  refusal             text check (refusal in ('already-over', 'roles-differ')),
  check ((referee is null) = (reference is null) and (referee is null) = (worktree is null)),
  check ((state in ('open', 'paused', 'stalled')) = (holder is not null)),
  check ((state = 'ended') = (end_reason is not null) and (state = 'ended') = (ended_at is not null)),
  check ((end_reason = 'refused') = (refusal is not null)),
  check (answered_generation <= asked_generation)
);
```

### `rally_parties`

```sql
create table rally_parties (
  rally        uuid not null references rallies (id),
  launch       text not null references launches (id),
  opener       boolean not null,
  label        text,                                   -- role label (DEC-049); null without a referee
  live         boolean not null default true,          -- false once the rally ends; carries the constraint below
  last_act_at  timestamptz,                            -- last rally message, report-turn or stop attempt (DEC-059 c)
  primary key (rally, launch)
);
create unique index one_live_rally_per_launch on rally_parties (launch) where live;   -- DEC-050
create unique index one_opener_per_rally on rally_parties (rally) where opener;
```

The parties are rows, not two columns of `rallies`, so that "a launch is in at most one live rally" is one partial unique index. `live`
copies `state <> 'ended'` onto the party rows because a partial index cannot look at another table; the fact that ends a rally sets
both in one statement. The core already refuses a second rally (§4); the index is the store's guard if the core were wrong.

### `stop_attempts`

```sql
create table stop_attempts (
  id          uuid not null,                           -- the hook's attempt ID (DEC-058)
  launch      text not null references launches (id),  -- IDs are per launch: another launch's ID is unknown here
  rally       uuid not null references rallies (id),
  hold        integer not null,                        -- the rally's passes when it began: the hold it belongs to
  generation  bigint,                                  -- its target; null without a referee
  started_at  timestamptz not null default now(),      -- the tick's deadline case (§7)
  outcome     text check (outcome in ('refused', 'allowed')),  -- null: unresolved
  primary key (launch, id)
);
create index stop_attempts_by_rally on stop_attempts (rally, launch);
```

An attempt is a row, not a column of the party, so an old attempt ID stays known after a newer attempt or a pass: a late retry of it
finds its row, sees its hold is over, and changes nothing (§7). The hold is identified by `passes`, which grows by one at every pass.
Rows are small and one per stop of a holder; they are kept with the rally.

### `messages`, `launches`

```sql
alter table messages drop constraint messages_check,          -- the kind/sender/text rule of 0002 (names as PostgreSQL made them)
  drop constraint messages_kind_check,
  add constraint messages_kind_check check (kind in ('message', 'stranded-notice', 'turn-notice', 'rally-notice')),
  add column rally uuid references rallies (id),              -- rally mail and rally notices; null otherwise
  add constraint messages_check check (
       (kind = 'message'         and sender is not null and text is not null and notice_of is null)
    or (kind = 'stranded-notice' and sender is null and text is null and notice_of is not null and rally is null)
    or (kind in ('turn-notice', 'rally-notice')
                                 and sender is null and text is not null and notice_of is null and rally is not null));
create index messages_by_rally on messages (rally) where rally is not null;
alter table launches add column turn_at timestamptz;          -- last turn start (DEC-059 b, c; DEC-060)
```

A turn notice and a rally notice store their text, unlike a stranded notice, which the client words from the message it was about. Their
words depend on the rally at the moment they were sent (round, holder, next action), so the core builds them then (DEC-051, DEC-032), and
the text in the row is exactly what the agent sees. It is broker text, never peer or referee text.

A turn notice gets a wake row, inserted with its delivery like a message's (`:message-sent`'s `:wake`). A rally notice gets none: it is
quiet (DEC-052). A rally notice to the human (a stalled rally, DEC-059) is a delivery to the address `human`; `decide-rally` adds
SL-007's `:notify` effect for it explicitly, through `notify-effects` (§4), since storing a delivery raises nothing by itself.

### Facts

The store applies new facts in `store-fact`, one transaction per change as now:

| Fact | Store |
|---|---|
| `(:rally-opened :rally :state :holder :referee :reference :worktree :project :round-limit :parties)` | `rallies` row; two `rally_parties` rows (`:parties` holds launch, opener flag and label). With a holder (no referee): `holder`, and `hold_started_at` = `notice_at` = now (C-117) |
| `(:rally-bound :rally :holder)` | state `open`, holder, `hold_started_at` = `notice_at` = now, `notice` null: a first hold's `N` is the bind |
| `(:turn-passed :rally :from :holder :passes)` | holder, passes, `hold_started_at` = now; `notice`, `notice_at`, `stop_allowed_at`, `refusals`, `nudges` cleared. `:from`, the old holder, is for the tail event only |
| `(:rally-noticed :rally :delivery)` | `notice`, `notice_at`: the turn notice that is now `N` (also for a nudge) |
| `(:rally-nudged :rally :nudges)` | `nudges` |
| `(:rally-state-changed :rally :state)` | state `paused`, `open` or `stalled` |
| `(:rally-ended :rally :reason :refusal :passes)` | state `ended`, `ended_at`, `end_reason`, `refusal`, `passes`; holder and hold columns cleared; every party row `live = false` |
| `(:referee-asked :rally :generation)` | `asked_generation`; `ask_again = false` |
| `(:referee-again :rally)` | `ask_again = true` |
| `(:referee-answered :rally :generation)` | `answered_generation`, `answered_at`; `faults = 0`, `fault` null |
| `(:referee-faulted :rally :generation :code)` | `answered_generation`, `answered_at`, `faults + 1`, `fault` |
| `(:stop-attempted :rally :launch :attempt :hold :generation)` | a `stop_attempts` row |
| `(:stop-resolved :launch :attempt :outcome)` | `outcome` of the row keyed `(launch, attempt)` |
| `(:stop-refused :rally :refusals)` | `refusals` |
| `(:stop-allowed :rally)` | `stop_allowed_at`: the holder's drop marker, only ever for the holder of an open rally (§7) |
| `(:rally-paused :rally :delivery)` | state `paused`; with `:mail-seen` and `:wakes-changed` from `see` over the pending notice |
| `(:party-acted :rally :launch)` | the party's `last_act_at` |

Rally messages and notices reuse `:message-sent` and a new `:rally` key on it; a turn notice is `:message-sent` with `:kind turn-notice`
and `:wake waiting`. `:turn-started` sets `turn_at`, and `:run-started`, which already clears `turn`, clears `turn_at` with it. Acknowledging a superseded or final turn notice reuses `:delivery-acknowledged`, with
the launch of the rally's holder as `:launch`.

### Time

The core never reads a clock. The store's reads give it ages in seconds, computed by PostgreSQL as `now() - <timestamp>`, the way
`read-last-hint` gives a hint's age today. The broker's tests age a rally by moving its timestamps back (`age-rally`, like the existing
`age-hint`), so 5-minute and 30-minute rules are tested in milliseconds (POL-001, §10).

<!-- doctrine:section sec-4 -->
## 4. The broker core

### Where rally decisions live

A new pure module, `broker/core/rally.lisp`, holds every rally rule of §2. It reads nothing and runs nothing: the broker passes it a
**rally view** read in the change's transaction, and it returns bodies (facts without their stamp), an answer value where a request
asked, and effects. It sits beside `core/mail.lisp` and `core/wakes.lisp`. It uses `wakes.lisp` (for `see`, below) and never `mail.lisp`, which
calls it, so it stays pure with no cycle (C-143); `mail.lisp` and `decide.lisp` call it.

```mermaid
flowchart TB
  subgraph inputs["inputs, each one change"]
    req["launch requests:<br/>rally-open, rally-close, send, reply,<br/>ack, report-turn, stop-check, report-interrupt"]
    hum["human request: rally-stop"]
    ans["referee-answered (from a run)"]
    tick["rally-tick (check loop)"]
    ret["check: launch :gone"]
  end
  decide["decide.lisp<br/>(per launch)"]
  drally["decide-rally<br/>(per rally)"]
  mail["mail.lisp<br/>send / reply / ack answers"]
  core["rally.lisp (pure)<br/>§2's table · drop rules · notice words · answer parsing"]
  req --> decide
  ret --> decide
  hum --> drally
  ans --> drally
  tick --> drally
  decide --> mail --> core
  decide --> core
  drally --> core
```

The diagram shows the two ways in. A request that arrives on a launch socket, and a launch's retirement, are decided per launch as now,
by `decide`, with the launch's rally view added to its reads. A change that belongs to no launch (the human's `rally-stop`, a referee's
answer, the check loop's tick) is decided per rally by a new `decide-rally`, committed with no memory key, as `decide-cap` and the
human's requests are today. Both reach the same functions in `rally.lisp`, so each rule of §2 is written once.

### The rally view

```lisp
(defstruct (rally-party (:predicate nil) (:copier nil))
  (launch nil :type string :read-only t)              ; launch ID text
  (name nil :type string :read-only t)                ; e.g. "postal.14", for notice words
  (opener-p nil :type boolean :read-only t)
  (label nil :type (or null string) :read-only t)
  (act-age nil :type (or null real) :read-only t)     ; seconds since last_act_at
  (turn-age nil :type (or null real) :read-only t)    ; seconds since the launch's turn_at
  (holder-attempt nil :type (or null stop-attempt) :read-only t))   ; for the tick: the holder's oldest unresolved attempt in this hold, else its latest (C-147)

(defstruct (stop-attempt (:predicate nil) (:copier nil))
  (id nil :type string :read-only t)
  (hold nil :type (integer 0) :read-only t)            ; the rally's passes when it began
  (generation nil :type (or null integer) :read-only t)
  (age nil :type real :read-only t)
  (outcome nil :type (member nil :refused :allowed) :read-only t))

(defstruct (rally-view (:predicate nil) (:copier nil))
  (id nil :type string :read-only t)
  (state nil :type (member :binding :open :paused :stalled :ended) :read-only t)
  (referee nil :type (or null string) :read-only t)
  (reference nil :type (or null string) :read-only t)
  (round-limit nil :type (integer 1) :read-only t)
  (passes nil :type (integer 0) :read-only t)
  (holder nil :type (or null string) :read-only t)
  (parties nil :type list :read-only t)                ; two rally-party
  (notice nil :type (or null string) :read-only t)     ; N's delivery
  (notice-age nil :type (or null real) :read-only t)
  (notice-seen-p nil :type boolean :read-only t)       ; wake seen_at, or acknowledged
  (stop-allowed-since-notice-p nil :type boolean :read-only t)  ; stop_allowed_at set, and notice_at null or not later
  (refusals 0 :type (integer 0) :read-only t)
  (nudges 0 :type (integer 0) :read-only t)
  (asked 0 :type (integer 0) :read-only t)             ; generations
  (answered 0 :type (integer 0) :read-only t)
  (answered-age nil :type (or null real) :read-only t)
  (ask-again-p nil :type boolean :read-only t)
  (faults 0 :type (integer 0) :read-only t))
```

`store.lisp` gains `read-rally-view` (by rally ID) and `read-launch-rally` (the live rally of a launch, or NIL), each one query over
`rallies`, `rally_parties`, `launches` and the notice's wake and acknowledgement. Ages are `now() - timestamp` in PostgreSQL, as `read-last-hint`
does (§3, Time).

### Each input

| Input | Way in | Reads added | Rule (`rally.lisp`) | Facts | Effects |
|---|---|---|---|---|---|
| `rally-open` | `decide`, launch | caller's and other's launch (live, project, confinement, worktree), each one's live rally, registered referee names, new rally ID | `open-answer` (below) | `:rally-opened`; with a referee `:referee-asked` 1 | `:answer`; `(:ask-referee rally 1)` |
| `rally-close` | `decide`, launch | caller's live rally; send reads for `text`; the other party's open wakes | rule 3 (below) | the final message's facts, then `:rally-ended` | `:answer` |
| `rally-stop` | `decide-rally`, human | the rally (short ID, DEC-039); the holder's open wakes | rule 2 | `:rally-ended` and the end notices | `:answer` |
| `send`, `reply` | `decide`, launch | the rally of the pair, if open | `rally-mail` (below) | as today, plus rally bodies | as today, plus an ask |
| `ack` | `decide`, launch | caller's live rally | ask (not an act: no `:party-acted`) | as today, plus ask | ask |
| `report-turn` | `decide`, launch | caller's live rally | activity; rule 12 | as today (`:turn-started` sets `launches.turn_at`), plus `:party-acted`, `:rally-state-changed` | ask |
| `stop-check` | `decide`, launch | caller's live rally; the attempt's row, if any; the connection's run | §7 | `:stop-attempted`, then the holder's `:party-acted` on an attempt's first request (C-156); `:stop-resolved`, `:stop-refused`, `:stop-allowed` | `:answer`; ask |
| `report-interrupt` | `decide`, launch | caller's live rally; the connection's run; stored turn; the holder's open wakes | rule 11, §7 Interrupts | `:rally-paused` | `:answer` |
| `referee-answered` | `decide-rally` | the rally; the holder's open wakes | rules 4–10 | `:referee-answered` or `:referee-faulted`, then §2's (rule 7: `:rally-bound`) | ask again; none else |
| `rally-tick` | `decide-rally` | the rally; the holder's open wakes; the run claim and the fresh set in memory | the timer, rules 13–14, restart, stop deadline | `:referee-asked`, `:stop-resolved`, `:stop-allowed`, `:rally-nudged`, `:message-sent`, `:rally-noticed`, `:rally-state-changed` | `:ask-referee`; `:notify` at a stall |
| check `:gone`; a new run (check or hello) | `decide`, launch | the launch's live rally; the other party's open wakes | rule 1 | `:rally-ended` (party-gone) and the end notices | none new |

"Activity" and "ask" are one function, `ask-bodies`: if no run is outstanding (`asked = answered`), the bodies `:referee-asked asked+1` and
the effect `(:ask-referee rally asked+1)`; if one is (`asked > answered`), `:referee-again`, unless `ask-again-p` is already true. Without a
referee it returns nothing. Activity also records `:party-acted` for the acting party (DEC-059 c): a rally message that does not pass the
turn, a `report-turn`, or a stop attempt's first request by the holder. An `ack` asks but is not an act, so it does not restart
condition c's 30-minute clock (§2; decided at plan, C-154, C-164). A message that passes the turn records none: it starts a new hold.

Every input that can pass or end the rally reads the holder's open wakes, to settle its notice, and gets its notice's message and
delivery IDs minted before `decide` (C-543).

### `rally-open`

`rally-open`, `rally-close` and `rally-stop` resolve their request record first, as `answer-mail` does (`core/mail.lisp:731`): a retry with
the same request ID and content replays the stored result, whatever has happened since (the rally ended, another opened); the same ID with
other content is `request-conflict`. Only a fresh request reaches the rules below.

`open-answer` refuses, in this order, each with a `bad-message` or a new error code (§6):

1. A referee field given without the other three, a reference or label outside its grammar, two equal labels, or a limit outside 1–20
   (`bad-message`; DEC-062, DEC-044).
2. `with` names no live launch, or names the caller (`no-such-launch`, `bad-message`), or a launch of another project
   (`other-project`; rallies stay within a project, with RSK-002's meaning of project).
3. Either launch is in a live rally (`rally-busy`; DEC-050).
4. The caller is jailed and the other is not (`jail-upwards`; DEC-046).
5. The referee name is not registered (`no-such-referee`; DEC-054).
6. With a referee, the two launches' worktrees differ (`worktree-differs`; DEC-055).

Otherwise it accepts. Without a referee: `:rally-opened` with state `open`, holder the opener, `passes 0`, and `notice_at` the open
itself; no turn notice, since the opener is in a turn now, and that first hold counts as seen (§2, The dropped ball). With one: state `binding`, `worktree` the opener's, labels `mine`/`theirs` on the parties, and an ask. The answer is
`{rally, state}`. The other party learns of the rally from its first turn notice, unless the rally ends while binding for a reason
other than the referee's refusal: then its first word is the quiet end notice (§2, DEC-052; ISS-012).

### Rally mail

`send` and `reply` answers in `mail.lisp` take the open rally of the caller and the recipient as part of their reads (`send-reads`,
`reply-reads` gain `rally`, a `rally-view` or NIL). Only an **open, paused or stalled** rally counts: while binding, mail is ordinary (§2).
With such a rally:

- The message's wake is NIL whatever the message type and `quiet`: rally mail never wakes by its own type (DEC-050). Q16's
  `reply-wakes-p` is not consulted.
- `:message-sent` carries `:rally`.
- Without a referee, if the caller is the holder and this is its first message in the hold, the message passes the turn (rule 10):
  `turn-pass-bodies` adds `:turn-passed`, the turn notice to the other party, and the acknowledgement of the caller's pending notice; the
  cap does not count it (DEC-057). A pass that completes the last round ends the rally instead (rule 9).
- With a referee, it is activity: `ask-bodies`.
- The answer gains `"rally": {"id", "turn"}`, where `turn` is `"passed"` (with `"woken"`: the other's name), `"ended"` (with `"reason":
  "limit"`, when the message made the final pass: nobody is woken, and the other party reads it with the quiet end notice), `"unchanged"`,
  or `"referee"` (the referee decides). This is the rally share of ISS-005's clearer results (DEC-063). Tests check that the answer
  and the stored wake rows agree.

A reply to a turn notice or a rally notice is refused as `not-replyable`, as for a stranded notice, with words saying that a notice
from postal cannot be replied to and to use `ack`.

### Run claims

`commit-change` releases the state lock before it carries out effects, so a tick could see an asked generation with no run yet and ask
for it again. To close that window, a change that yields `(:ask-referee rally g)` also records the claim `rally → g` in the broker's
memory **inside** `commit-change`, under the lock, as it sets a launch's attachments today. The runner thread is started by the effect;
the claim is removed when its `referee-answered` change commits. The tick's restart step asks only for a generation with no claim. So
each generation has at most one run, and the answer rule (The referee's answer, below) drops any second answer. An `:ask-referee`
whose generation is already claimed is not carried out, and the tick counts a claim only when it equals `asked`. The claim is dropped
under the lock just after its `referee-answered` change commits, matched to its generation.

### Closing

`rally-close {rally, text?}` is one transaction with one end (DEC-052). A fresh close reads the caller's membership of that rally from
`rally_parties`, live or not: not a party is `no-such-rally`, a party to an ended rally is `rally-ended`. `rally-stop` by the human sees
every rally, with the same two codes. With text, the final message goes through the send rules (cap,
replay by request ID, size) and is stored as rally mail with no wake, no pass, no ask and no turn notice; if the cap refuses it, the
whole close is refused (`cap-reached`), and nothing changes. Then `:rally-ended` (closed) and the end notices. Because the end is
decided in the same call, a close at the final pass cannot also end the rally by limit, and the other party is never woken by the
closing text: it reads it with the end notice at its next turn start. The close's answer has no `rally` member, unlike a send's. A
binding rally can be closed; its text then goes as ordinary
quiet mail, since binding mail is ordinary (§2).

### Turn passing and notices

`turn-pass-bodies (view to-launch)` is the one function for a pass, called from rally mail and from a referee's answer:

```lisp
(:turn-passed :rally R :holder TO :passes P+1)
(:message-sent :message M :kind "turn-notice" :rally R :text WORDS :delivery D :recipient TO :wake t)
(:rally-noticed :rally R :delivery D)
(:delivery-acknowledged :delivery OLD-N)     ; the old holder's notice, if still pending,
(:mail-seen :deliveries (OLD-N))              ; and its wake settled as an ack settles it
(:wakes-changed :status unneeded :deliveries (OLD-N))   ; (wakes:see over the old holder's open wakes)
```

Settling uses `see` from `core/wakes.lisp`, the function an ordinary `ack` uses, over the old holder's open wakes, which the reads carry.
An acknowledgement alone would leave a waiting wake that `next-step` still acts on. A hint already sent cannot be recalled; when it ends,
`status-after` finds the wake seen and makes it `unneeded`, so it is never retried. Every end settles a pending notice the same way.

The final pass (`passes + 1 = 2 × limit`) is not a `:turn-passed`: it is `(:rally-ended :reason limit :passes 2L)` with the end notices,
and no turn notice.

A nudge is the same `:message-sent` and `:rally-noticed`, in nudge words, plus `:rally-nudged`; the superseded notice is acknowledged
(DEC-051). The message and delivery IDs are minted before `decide`, as for mail, and passed in the reads.

`notice-text (kind view holder other)` builds every rally text, for `kind` one of `turn`, `nudge`, `bound`, `refused`, `ended`, `stalled`.
Fixed words, with values from the view only: the rally's short ID, the other party's name, the referee and reference or "no referee",
the holder's role label, the round as `n/limit`, and the next action (DEC-051, DEC-032). For example:

```text
postal: your turn in rally 3f9a21c0 with postal.17 (round 4/20). Referee doctrine-rv RV-042: you are the responder.
Act on the review in doctrine; the turn passes when the referee says so. To end the rally, use postal_rally_close.
```

```text
postal: your turn in rally 7c01d4e2 with postal.15 (round 2/20). No referee: your next message to postal.15 passes the turn.
To end the rally, use postal_rally_close.
```

### The referee's answer

The runner (§5) returns the run's exit status and its stdout as text. `referee-answered` carries `{rally, generation, exit, stdout}`, or
`{rally, generation, failure}` for a start failure or a timeout. `parse-answer` in `rally.lisp`, pure, turns it into either an answer
`(turn over parties)` or a fault code: `start-failed`, `timeout`, `exit-nonzero`, `too-long`, `bad-json`, `bad-shape` (not `{turn, over, parties}`,
`turn` null with `over` false), `not-a-party` (`turn` names no party label), `roles-differ` after binding. Then `decide-rally` applies:
rule 4 on a fault, rules 5–7 while binding (rule 7 records `(:rally-bound :rally :holder)`), 8–10 after. A run ended by a signal
reads as `exit-nonzero`. An answer is accepted only for the outstanding generation (`generation = asked > answered`); any other, a duplicate or a late one, or one
for an ended rally, is dropped (no facts). If `ask-again-p`, the answer's bodies end with the next ask.

### The tick

The check loop (`check-launches`) runs, after the launches, `check-rallies`: for each live rally, one `decide-rally` change with a
`rally-tick` input. The tick, in order:

1. **Restart.** A run is outstanding in the store (`asked > answered`) but has no claim in memory: issue `(:ask-referee rally asked)`
   again (DEC-061). After a broker start every live rally with a referee is asked once: the broker's memory starts with a `fresh` set
   holding the live rallies read when the broker is made, and a rally leaves it once its first tick's change commits (a failed tick
   keeps it fresh); that tick asks it (`ask-bodies`) unless step 1 has just restarted it. A rally opened after the start already has
   its own claimed run, so it is never in the set. A tick makes at most one ask: restart, else fresh, else the timer.
2. **Timer.** Any live rally with a referee (binding, open, paused or stalled), nothing outstanding, and `answered-age ≥ 60 s`:
   `ask-bodies` (DEC-048). A silent pass or end made outside postal is found within a minute in every state, and a binding rally whose
   first answer faulted is retried though it has no holder to act.
3. **Stop deadline.** Open, and the holder's attempt in this hold is unresolved and 5 s old or more: `:stop-resolved` (the holder's launch and attempt ID, `allowed`) and
   `:stop-allowed` (§7). Known gap (ISS-011): the step keys on the state at the tick, so an attempt begun while the rally was binding or
   paused, in the same hold and still unresolved when the rally opens, is recorded allowed at once. That sets the drop marker, which can
   nudge at once and spend one of the hold's two nudges. ISS-011 owns when such an attempt should count, and the change.
4. **Dropped ball.** Open, and §2's condition a, b or c holds: rule 13 (nudge) if `nudges < 2` and the last nudge is 5 min old or more;
   rule 14 (stalled, and a rally notice to `human`) if `nudges = 2`. `decide-rally` passes the stall's facts through `notify-effects`
   (`core/decide.lisp:214`), with broker words as title and no sender, so the commit carries a `:notify` effect.

Steps 3 and 4 are exclusive in one tick: a drop that step 3 has just recorded is found by step 4 at the next tick, since a
`:stop-allowed` in the same transaction would not yet count as since `N`.

Ticks that change nothing write nothing: `commit-change` with no facts commits an empty transaction. A tick reads one rally, so its cost
grows with live rallies, which are few (one per launch at most).

### Retirement and new runs

`decide-check`'s `:gone` clause already strands the launch's mail and settles its wakes. It, and both new-run paths (`decide-check`'s
new-run clause, `core/decide.lisp:296`, and `decide-hello`, `:333`), gain `rally-retirement-bodies` from the launch's live rally:
`:rally-ended` with reason `party-gone`, and the end notice to the other party. It also settles the holder's pending turn notice,
whichever party holds it, with the same acknowledgement and `see` as a pass, with one exception: on `:gone`, a notice held by the retiring
launch itself is stranded with its other mail instead, and `notice-due-p` (`core/mail.lisp:763`) sends a stranded notice only for kind
`message`, so it strands silently. The new-run paths strand nothing, so there the restarting holder's notice is settled like any other:
the new session is never woken for an ended rally. Its ordinary mail stays pending for the new run, as today.

### The cap

`cap-refusal` gains one exception, decided by the rally view the send already carries: the message that passes the turn in a rally
without a referee is not counted and not refused (DEC-057). Every other rally message counts as today.

<!-- doctrine:section sec-5 -->
## 5. The referee

### Contract

A referee is a program. The broker runs it with exactly two arguments, its own path and the reference (`argv[0]` and `argv[1]`; SBCL's
`run-program` sets `argv[0]` itself, so the runner passes only the reference), never through a shell, in the
rally's worktree (DEC-055), with the broker's own environment: nothing from either party reaches it but the reference (DEC-062). It must
only read, run nothing taken from the worktree, and print one JSON object on stdout, then exit 0:

```json
{"turn": "responder", "over": false, "parties": ["raiser", "responder"]}
```

| Field | Value |
|---|---|
| `turn` | The role label of the party whose turn it is; `null` only with `over: true` (DEC-056). |
| `over` | `true` when the exchange is finished. |
| `parties` | The two role labels, in any order. |

Unknown fields are ignored (DEC-007's rule for answers, applied here). Anything else is a fault (§4, The referee's answer).

### Registry

`main.lisp` gains `referees (environment)`, read once at start from the whole environment beside `notify-command`. Every variable
`POSTAL_REFEREE_<NAME>` whose value is not blank (blank is checked first, and ignored) registers the name `<NAME>` lower-cased with `_` as `-` (DEC-054). `<NAME>` must be `[A-Z0-9][A-Z0-9_]*`, so the mapping is
one to one and two variables can never give the same name. A value that is not an absolute path, or a `<NAME>` outside that form, stops
the broker with the variable named, like `POSTAL_NOTIFY`. The broker logs the registered
names at start. Values are trimmed as `POSTAL_NOTIFY`'s are. The registry is a list of `(name . path)`, sorted by name, passed to
`run-broker`; `rally-open`'s reads carry the names only, and the
runner looks the path up.

The human sets them in the broker's user unit through `~/flakes`; the doctrine referee is
`POSTAL_REFEREE_DOCTRINE_RV=/…/bin/postal-referee-doctrine-rv`.

### The runner

The notifier's process code (`broker/notifier.lisp:83-137`) is moved to a new file, `broker/process-runner.lisp`, and widened into one
bounded whole-run contract:

```lisp
(defun run-program-with-deadline (program arguments &key directory limit capture stop-p)
  "Run PROGRAM with ARGUMENTS in DIRECTORY, no shell, as the leader of a new process group. Until the
group's work is done, LIMIT seconds pass, or STOP-P returns true, drain stdout and stderr together
without blocking. When CAPTURE is true, keep at most 64 KiB of stdout and the first 200 characters of
stderr, and keep draining past those caps. At the end, whatever happened, send SIGKILL to the whole
group, reap the leader, and close both pipes. Return the outcome (an exit code, :TIMEOUT, :STOPPED,
:START-FAILED or :TOO-LONG), stdout as octets, and stderr's head as text.")
;; LIMIT is required. Any error of RUN-PROGRAM itself (a missing program or directory) is :START-FAILED.
```

- **Both pipes, concurrently.** The wait loop polls both pipes with non-blocking reads (`serve-event` on their descriptors) on every
  pass, so a child that floods stderr while stdout is idle never blocks on a full pipe.
- **The deadline covers the whole run**, capture included. No read waits for an end of file: a descendant that keeps a pipe open after
  the leader exits is ended by the group kill at the deadline, and the pipes are closed then.
- **The group is always killed at the end**, even when the leader has exited, so no descendant outlives the run. Today's
  `reap-process` kills only while the leader is alive (`notifier.lisp:97-104`); the new routine does not ask.
- **Bounded faults.** More than 64 KiB of stdout is `:too-long` (the group is killed at once). Stdout that is not valid UTF-8 is
  `bad-json`, decided in the core when it decodes the octets.

The notifier calls it with `:capture nil` and no directory: today's behaviour, plus the whole-group kill. A new `broker/referee.lisp`
calls it with the rally's worktree, `:limit` the broker's referee limit (10 s, DEC-053; a key of `make-broker`, so tests set it to
0.5 s), `:capture t` (DEC-048), and `stop-p` reading the broker's stop flag.

`referee.lisp` owns one thing: the `:ask-referee` effect. `carry-out` starts a thread per run (DEC-048: at most one per rally, by the
claim of §4), named `postal referee <rally short ID>`. The thread runs the program, then commits a `referee-answered` change through
`decide-rally`, and ends. If the effect cannot start the run (the referee's name is no longer registered after a restart, or the thread
cannot be created), `carry-out` commits the same `referee-answered` change itself, with `start-failed`: a fault like any other (DEC-053),
which also releases the claim, so the tick asks again and three such faults end the rally. Every claim change, and every answer, is
matched to the claim's generation under the lock: a late answer for another generation is dropped (§4). Stderr text goes only to the broker log (RSK-003, DEC-053). A failure of the change itself (the store is lost)
is logged; the claim is dropped, and the tick's restart step asks again when the store is back.

At stop, `stop-broker` sets the stop flag, which kills running referees within one poll interval, and joins their threads with the same
limit the notifier's join uses. A killed run answers nothing; its generation stays outstanding and is asked again at the next start
(DEC-061).

```mermaid
sequenceDiagram
  participant P as party (hook/adapter)
  participant B as broker change path
  participant M as broker memory
  participant T as referee thread
  participant R as referee command
  P->>B: activity (send, ack, report-turn, stop-check)
  B->>B: decide: :referee-asked g
  B->>M: claim rally → g (under the lock)
  B-->>P: answer
  B->>T: effect :ask-referee rally g
  T->>R: exec path, reference (cwd = worktree, 10 s)
  R-->>T: stdout JSON, exit 0
  T->>B: referee-answered {rally, g, exit, stdout}
  B->>B: decide-rally: parse, §2 rules, facts
  B->>M: drop claim g (and claim g+1 if ask-again)
```

The diagram shows one run from the activity that causes it to the facts it produces. The party's request is answered before the run
starts; the claim is taken before the lock is released, so the tick cannot start the same generation; the answer is just another change.

### `doctrine-rv`

`referee/doctrine-rv.ts`, TypeScript on Node like the CLI (ADR-002), with one pure export and a thin main:

```ts
export type Answer = { turn: string | null; over: boolean; parties: [string, string] };

/** Maps `doctrine show <RV> --json` to the referee contract (DEC-056), or says why it cannot. */
export function mapReview(show: unknown): Answer | { error: string } {
  // review = show.review; raiser, responder: non-empty strings; awaiting: one of the three
  // "responder" → { turn: responder, over: false }
  // "raiser"    → { turn: raiser,    over: false }
  // "none"      → { turn: null,      over: true  }
  // parties: [raiser, responder]; anything else → { error }
}
```

`main` checks `argv[2]` against `^RV-[0-9]+$`, runs `doctrine show --json -- <ref>` with `execFile` (no shell), parses stdout, maps it,
and prints the answer, or prints the error to stderr and exits 1. It reads `concluded` nowhere. `doctrine` is found on the broker's
`PATH`; `doctrine show` starts no child process (DEC-062).

`flake.nix` builds `postal-referee-doctrine-rv` beside `postal-launch`: a wrapper that runs Node on `referee/doctrine-rv.ts`.

**Tests.** `referee/doctrine-rv.test.ts` runs `mapReview` in the gate against fixtures recorded from real ledgers under
`referee/fixtures/`: awaiting responder, awaiting raiser, concluded with nothing outstanding (`awaiting: none`), concluded with open
findings (`awaiting: responder`, from RV-042), and malformed shapes. `just check-doctrine-contract` runs `main` against the installed
`doctrine` and a live ledger, outside the gate, as IMP-538's stand-in until doctrine declares the fields stable.

<!-- doctrine:section sec-6 -->
## 6. Protocol

Every addition keeps protocol version 1: new request types, new optional answer fields, new error codes (DEC-007, DEC-022). Adapters
already ignore unknown answer fields. Each new request and answer gets valid examples under `protocol/examples/`, and each refusal an
invalid one, checked by the existing example tests.

### Requests

| Type | Socket | Roles | Fields | Replay |
|---|---|---|---|---|
| `rally-open` | launch | adapter, hook | `with` (launch ID), `limit?` (1–20: over 20 `field-too-long`, else `bad-message`), `referee?`, `ref?`, `mine?`, `theirs?` | by request ID (DEC-021) |
| `rally-close` | launch | adapter, hook | `rally` (UUID), `text?` (as `send`'s) | by request ID, before any other rule (§4) |
| `rally-show` | launch | adapter, hook | `rally?` | a view: none |
| `stop-check` | launch | adapter, hook | `attempt` (UUID) | by attempt, per launch: an attempt ID is never forgotten; `{expired: true}` after its hold (§7) |
| `report-interrupt` | launch | adapter, hook | `turn` (as `report-turn`'s) | idempotent: only the current run and turn act (§7) |
| `rally-stop` | human | human | `rally` (UUID or a prefix of 6+, DEC-039; several matches: `ambiguous-id` with candidates) | by request ID (DEC-036) |
| `rally-show` | human | human | `rally?` (UUID or prefix) | a view: none |

`referee`, `ref`, `mine` and `theirs` come all four or none (`bad-message`). `ref` is 1–64 characters of `[A-Za-z0-9._:-]` starting with a
letter or digit; `mine` and `theirs` 1–64 of `[a-z0-9._-]`, starting likewise, and different; `referee` is 1–64 characters, a
registry name (DEC-062, DEC-054). Over-long values get `field-too-long` as today. DEC-038's socket table gains these rows; the admin socket gains nothing.

`rally-show` on the launch socket shows only the caller's rallies: the live one, and with `rally` an ended one it was a party to. On the
human socket it shows every live rally, or one by ID, ended or not; the list is fitted under the 960 KiB answer bound with `more` (§8).
It is a view (`read-under-lock`).

### Answers

```json
{"type": "result", "id": "…", "value": {"rally": "3f9a21c0-…", "state": "binding"}}
```

`rally-open` answers `{rally, state}`, `state` being `binding` or `open`. `rally-close` and `rally-stop` answer `{rally, state: "ended",
reason}`, and `rally-close` with text adds the final message's `message` and `delivery`. `report-interrupt` answers `{rally, state}`
while the caller is in a live rally, and `{}` otherwise.

`stop-check` answers:

```json
{"hold": true, "rally": "3f9a21c0-…", "pending": false, "words": "postal: you hold the turn in rally 3f9a21c0 …"}
```

`rally` and `words` are absent when `hold` is false and the caller is in no live rally; while it is in one, every answer carries them,
and the hook uses `words` only with `hold: true`. `words` is fixed broker text (DEC-032) that the hook passes to the harness as the
reason for continuing (§7).

`rally-show` answers `{rallies: [rally object]}`:

```json
{"id": "3f9a21c0-…", "state": "open", "opened_at": "…", "referee": "doctrine-rv", "reference": "RV-042",
 "round": 4, "limit": 20, "holder": "postal.15@…",
 "parties": [{"launch": "postal.15@…", "name": "postal.15", "label": "responder", "opener": true,  "since_turn": 42},
             {"launch": "postal.17@…", "name": "postal.17", "label": "raiser",    "opener": false, "since_turn": 610}],
 "refusals": 1, "nudges": 0, "fault": null, "end_reason": null}
```

`round` is `min(limit, floor(passes / 2) + 1)`; `since_turn` is seconds since the party's last turn start, or null (DEC-060).

`send` and `reply` answers inside an open rally gain:

```json
"rally": {"id": "3f9a21c0-…", "turn": "passed", "woken": "postal.17"}
```

with `turn` one of `passed` (and `woken`), `ended` (and `reason: "limit"`, no `woken`), `unchanged`, `referee` (§4, Rally mail). Their `wake` field reads `quiet` for rally mail, which
is true: the message itself wakes nobody.

### Errors

| Code | When |
|---|---|
| `rally-busy` | Either launch is already in a live rally (DEC-050). |
| `jail-upwards` | A jailed opener names an unjailed launch (DEC-046). |
| `no-such-referee` | The referee name is not registered (DEC-054). |
| `worktree-differs` | A rally with a referee between launches in different worktrees (DEC-055). |
| `other-project` | The launches are in different projects. |
| `no-such-rally` | `rally-close`, `rally-stop` or `rally-show` names no rally the caller may see. |
| `rally-ended` | `rally-close` or `rally-stop` of an ended rally. |

`no-such-launch`, `bad-message`, `field-too-long`, `cap-reached` and `retired` keep their meanings. The refusal of a rally that the referee
refuses at binding is not an error: the open succeeded, and the outcome comes later as a rally notice and in `rally-show` (DEC-049).

### `tail` events

DEC-040's events gain one per rally fact the human sees (DEC-063): `rally-opened`, `rally-refused`, `turn-passed` (with round and limit),
`rally-nudged`, `rally-paused`, `rally-stalled`, `rally-resumed`, `referee-faulted` (with code), `rally-ended` (with reason). Each carries
`rally`, `project` (stored at open, §3, so a later new run cannot change it), `referee`, `reference` and `parties` (`[{launch, name}]`,
opener first), so the human can read the detail through the referee's own CLI. `turn-passed` adds `from`, `to`, `round` and `limit`;
`referee-faulted` adds `code`; `rally-ended` adds `reason`. `rally-stalled` and `rally-resumed` come from `:rally-state-changed`;
`:rally-bound` and `:rally-noticed` give no event, since the bind shows as its turn notice and rally notice.

**Filters** (DEC-040's `--from`, `--to`, `--project`). `--project` matches the rally's project. `turn-passed` is directional: `from` is
the old holder and `to` the new one, matched by launch ID or name as message events are. Every other rally event is symmetric: `--from`
or `--to` matches it when either party matches. So `postal tail --project postal` and `postal tail --from postal.15` both show a stall
of postal.15's rally. As for every tail event, the broker sends these fields and the CLI matches them (`cli/format.ts`); the `tail`
request gains no filter.

**History** (`tail --history N`). Rally events are built from stored rows like the rest of history: `rally-opened` from `opened_at`,
`rally-refused` and `rally-ended` from `ended_at` and the end reason, and turn notices and rally notices as the message rows they are.
The intermediate states (`turn-passed`, `rally-nudged`, `rally-paused`, `rally-stalled`, `rally-resumed`, `referee-faulted`) are
live-only, as intermediate wake statuses are today: a subscriber sees them as they happen, and history shows their effect through the
notices. The history/live boundary and the 960 KiB fit are unchanged. `referee-asked`, `referee-answered` without a change, `stop-*` and `party-acted` facts produce no event; they stay in the broker log.
Turn notices and rally notices are deliveries, so they appear as `tail`'s existing message events, named by their kind (`turn-notice`,
`rally-notice`) and with no sender, as a stranded notice is.

<!-- doctrine:section sec-7 -->
## 7. Hooks: the stop guard and interrupts

### The stop attempt

A **stop attempt** is one firing of a harness's end-of-turn hook in a launch. The hook mints an attempt ID (a UUID) at the start of
the firing and sends it with every `stop-check` of that firing. A blocked turn that ends again fires the hook again: a new attempt.

```mermaid
sequenceDiagram
  participant H as hook (holder's harness)
  participant B as broker
  participant T as referee thread
  H->>B: stop-check {attempt A}
  B->>B: new attempt: :stop-attempted A, target g = next ask (§4 ask-bodies)
  B-->>H: {hold: ?, pending: true}
  B->>T: :ask-referee g (or ask-again behind a running g-1)
  loop every 250 ms, at most 3 s
    H->>B: stop-check {attempt A}
    B-->>H: {pending: true}   (answered < g)
  end
  T->>B: referee-answered g
  H->>B: stop-check {attempt A}
  B->>B: resolve A once: hold → :stop-refused (refusals+1) / else :stop-allowed
  B-->>H: {hold: true, pending: false, words}
  H-->>H: block the stop with words as the reason
```

The diagram shows one attempt by the holder with a referee. Only the first request of an attempt changes anything that leads to a run;
the polls read. The attempt resolves once, and every later request with the same ID gets the same decision.

The broker's rule for `stop-check {attempt}` from launch L, in `rally.lisp`. Every attempt L has made is a row of `stop_attempts` (§3),
kept with the rally, so an attempt ID is never forgotten and never reused:

1. The request's run is not L's current run (the connection's hello names an older run): `{hold: false, pending: false}`, nothing
   stored. A report from an old run changes nothing, as `decide-report` already ensures for turn reports.
2. L is in no live rally, and the ID is unknown: `{hold: false, pending: false}`, nothing stored.
3. The ID is known for L: if its rally has ended, answer `{hold: false, pending: false}`. If its hold is not the rally's current hold
   (`passes`, which a pass increments), answer `{expired: true}` and store nothing: an expired attempt is never charged or re-armed.
   The hook, on `expired`, mints a new attempt ID and goes on polling within its original 3 s deadline, so a pass that made L the holder
   while it polled is enforced by the new attempt; a late replay of the old ID only ever gets `expired`. If the attempt is resolved,
   answer its stored outcome again. Otherwise go on to 5.
4. The ID is unknown for L and L is in a live rally: store it (`:stop-attempted`, with its hold, the rally's `passes`, and time). With a referee its target is
   the generation of an ask made now (`ask-bodies`: `asked + 1`, or ask-again behind a running run, whose follow-up is then `asked + 1`);
   without one, it has no target.
5. The attempt has a target above `answered`: `{pending: true}`, `hold` not decided, whatever the stored holder is, because the fresh
   answer may make L the holder (DEC-058).
6. Otherwise resolve it now, once, with `:stop-resolved {launch, attempt, outcome}`: `refused` when the rally is open, L is the holder and the
   hold's `refusals < 3`, adding `:stop-refused` (refusals + 1); else `allowed`. Only when the outcome is `allowed` **and** L is the holder of
   an open rally is the holder's drop marker set, by a separate `:stop-allowed` (condition a). A stop by the other party, or by anyone
   while the rally is paused, stalled or binding, resolves `allowed` and leaves the holder's clocks alone.

The hook gives up after 3 s and lets the harness stop. The broker learns of that from the attempt itself: the tick finds the holder's
attempt in the current hold still unresolved 5 s after it began, while the rally is open, and records `:stop-resolved` (`allowed`) and
`:stop-allowed` for it (condition a, the deadline case).

### The words

Fixed broker text, from `notice-text` (§4), for example:

```text
postal: you hold the turn in rally 3f9a21c0 with postal.17 (round 4/20). Referee doctrine-rv RV-042: you are the responder.
Act on the review in doctrine before you stop; the turn passes when the referee says so. If you need the human, say so and stop:
after 3 refusals while you hold the turn postal lets you stop. To end the rally, use postal_rally_close.
```

The words tell the agent the escape: it can always reach the human, at the cost of the rally stalling.

### Claude and Codex

Both register a `Stop` hook and an `Interrupt` hook running the same `hook/postal-hook.ts`, in `harness/claude/settings.json` and
`harness/codex/hooks.json`. `Stop` gets a hook timeout of 5 s; `Interrupt` gets 2 s, inside Codex's documented range of 1–3 s for that
event (`codex-2026-10-26/hooks.md:183-184`), and the hook's own 1 s limit applies. The shipped settings are checked in the real run. `client/main-session.ts`'s `readMainEvent` learns the two events (it ignores
`Stop` today); events of sub-agents are ignored, as now.

| Event | The hook does | Output |
|---|---|---|
| `Stop` | the stop attempt above, with its own limit of 4 s instead of the 1 s `DEFAULT_LIMIT` | `{"decision": "block", "reason": words}` to block; nothing to allow |
| `Interrupt` | `report-interrupt {turn}` with the interrupted turn's ID from the event (read as a prompt event's), within the 1 s limit; without a valid turn it does not connect | nothing |

The hook does not consult `stop_hook_active`: the broker's per-hold budget of three refusals is the loop guard (DEC-058), and it holds
across the harness's own guard. `stop-attempt` in `client/stop-attempt.ts` is the one stop attempt, used by the hook and by pi.
Whether a blocked stop starts a new turn ID, and so resets the send cap, is a plan verification item
(inq-20); DEC-057 makes the design independent of the answer.

### pi

`harness/pi/postal.ts` gains two handlers on the adapter connection it already holds:

- `agent_before_settle`: the stop attempt above. To block, it returns `{entries: [custom message with words], continue: true}`; pi allows
  one continuation per settle, and each continuation settles again, which is a new attempt.
- `agent_settled` of an aborted run (pi's settle event has no `aborted` field; the handler reads `ctx.signal?.aborted`): `report-interrupt` with the turn ID that `before_agent_start` reported. The extension keeps that ID
  in its own variable for the whole turn; today's `unseen` record, which `context` clears once the notice is in a request, is not it.
  pi suppresses continuation when aborted, so no stop attempt competes with it.

### Interrupts

`report-interrupt {turn}` pauses the rally (rule 11) only when it comes from L's current run and names L's stored current turn
(`launches.turn`), and L is the holder of an open rally; anything else, such as a late report of an earlier turn, is answered and changes
nothing. Pausing also stands down the holder's pending turn notice with `see` (`core/wakes.lisp:74`) over the holder's open wakes: the
notice's wake is marked seen and, if waiting, `unneeded`. It stays unacknowledged, so the holder still reads it at its next turn start,
which resumes the rally. A hint already attempting cannot be recalled, but because the wake is now seen, `status-after`
(`core/wakes.lisp:85`) makes it `unneeded` when that hint ends, even with `no-effect`: it can wake the session at most once, never again. Ordinary mail
keeps its wakes.

### Failure

Every failure lets the agent stop: a broker that does not answer, an error answer, the 3 s deadline, a hook that crashes. None of them
blocks a harness for more than its limit. The broker finds the consequences through the dropped-ball rules (§2): an unresolved attempt
(the deadline case), or a holder silent after its notice (a hook that never ran).

<!-- doctrine:section sec-10 -->
## 10. Verification

### Where the tests go

| Layer | File | What it proves | Speed |
|---|---|---|---|
| Pure core | `broker/t/core/rally-test.lisp` (new) | every row of §2's table, every refusal of `open-answer`, the drop conditions, the stop-attempt rules, answer parsing, notice words | milliseconds: views are built in the test, ages are numbers |
| Broker with store | `broker/t/rally-test.lisp` (new) | facts as stored, constraints, wakes, claims, the tick, restart, retirement and new runs | a test database; time moved with `age-rally` |
| Protocol | `broker/t/core/examples-test.lisp` (existing) | every new example under `protocol/examples/` parses or is refused as named | as today |
| Client and hooks | `client/*.test.ts`, `hook/postal-hook.test.ts`, `harness/pi/postal.test.ts` | tools, inbox text, `Stop` and `Interrupt` handling, pi handlers, against a stub broker | as today |
| Referee adapter | `referee/doctrine-rv.test.ts` (new) | `mapReview` over recorded fixtures | milliseconds |
| Launcher | `tests/launcher.test.ts` | jj workspace root and project (§9) | one throwaway repo |
| End to end | `tests/end-to-end.test.ts` | the RV-037 sequence with two stub launches and a stub referee | one broker |

`broker/t/rally-test.lisp` is a new gate part, `test-rally`, beside `test-wakes`, so it runs in parallel with the others. Both new Lisp
test files are registered in `postal-broker.asd`'s test system and `broker/t/package.lisp`, and `test-rally` joins `test-parts` in the
`justfile`. `referee/*.test.ts` joins `test-client`'s file list, and the fixtures are tracked files beside it, so `just gate` runs
them; a test asserts each fixture is present. No test sleeps
to pass a rally timer: core tests pass ages, and store tests call `age-rally` (like `age-hint`), which moves a rally's and its parties'
timestamps back. The tick is called directly, not waited for. The referee in store and end-to-end tests is a stub script in the test's
temporary directory that prints what the test wrote to a file, or sleeps, or exits non-zero, so every fault code is reachable without
doctrine.

**Budget.** The gate took 28 s of 30 after SL-007 (POL-001; measured at plan, C-461), with `test-broker` the critical path. At this
slice's end it takes 29–31 s (`test-broker` 22–24 s); CHR-011 owns the headroom. The new parts run in parallel; their cost is an estimate until
measured, and each phase records the gate's measured time. Real processes stay fast by injected limits: the referee limit is a broker
key (0.5 s in tests, §5), and the hook's poll interval and deadline are parameters of its tested function, as `TOOL_TIMES` is in pi. A
sleeping stub referee therefore times out in half a second, through the real runner, kill and reap.

The end-to-end rally test (broker, real adapter or hook process, wire, wake, stub referee) is required: it is the only test of the
whole sequence, which store tests do not exercise. It stays in the gate. If the gate goes over budget, the plan moves it to a named
recipe that is a required check before close, and records its result as evidence; it is never dropped.

### Key test cases

Grouped by what they protect; each names the decision or finding it witnesses.

**States (§2).**
- Each of rules 1–15, one test per row, including the order: an `over` answer that is also a pass ends `over`, not `limit`.
- Final pass: `passes` reaches `2 × limit`, the rally ends `limit`, holder and hold cleared, no turn notice (RV-042 F-9).
- A paused rally whose referee passes the turn reopens for the other party; a stalled one likewise; a stalled holder's acks, polls and
  turn starts change nothing (RV-042 F-3).
- Pauses and stalls do not count toward the limit.

**Opening.**
- Each refusal in order: bad fields, unknown launch, self, other project with and without a referee (RV-042 F-7), busy (either side),
  jailed opener with unjailed other (DEC-046), unregistered referee, worktree differs.
- Binding: good answer opens with the referee's holder and notifies the opener; `over` refuses `already-over`; wrong labels refuse
  `roles-differ`; the other party is never woken by a refused rally (DEC-049).
- Mail during binding keeps Q16: an ordinary first reply wakes, and a rally refused afterwards leaves it woken (RV-042 F-5).

**Turns and wakes.**
- No referee: the holder's first message passes, is free of the cap at the cap (DEC-057), wakes the other party through a turn notice,
  and settles the old notice; a second message in the hold, and the other party's message, pass nothing.
- With a referee: rally mail wakes nobody; the referee's answer passes; the send answer says `referee`.
- Superseded notice whose wake is waiting: never woken. Whose wake is attempting: the hint ends, the wake becomes `unneeded`, no retry,
  including after a `no-effect` result (RV-042 F-10).
- Every end settles the pending notice; a new run of the holder settles its own (RV-042 F-13).

**The dropped ball (§2, DEC-059).**
- b: unseen notice aged 5 min → nudge; aged 4:59 → nothing.
- c: notice seen by `inbox` mid-turn, no later turn start, no act for 30 min → nudge (RV-042 F-2).
- a: three attempts refused, the fourth allowed (`hold: false`) → nudge at the next tick, with the 5-minute spacing.
- A nudge restarts every condition: a drop that held before the second nudge does not stall the rally until it holds again after it,
  with a delayed healthy wake in between (RV-042 F-4).
- After two nudges a drop stalls, and the tick's commit carries one `:notify` to a stub notifier (RV-042 F-15).
- The opener's first hold without a referee: hook fails, no message, 30 min → nudge (RV-042 F-8).

**The stop guard (§7, DEC-058).**
- Fast referee: one attempt asks once, resolves on the next poll, refuses once; ten polls charge one refusal (RV-042 F-1).
- Slow referee (longer than the 250 ms poll): polls never ask again; resolution waits for the attempt's own generation.
- A run started before the attempt and finishing after it does not resolve the attempt (RV-042 F-1 contest).
- Stored holder is the other party, but the attempt's run makes the caller the holder: refused, not allowed.
- No referee: resolves at once. No live rally: `hold: false`, nothing stored.
- Replay of a resolved attempt returns the same decision; a turn pass voids an attempt; an attempt unresolved for 5 s records
  `:stop-allowed`.
- Three refusals per hold, then `hold: false`; the budget resets at a pass only.
- Attempt IDs: X refused, then Y, then a late retry of X answers X's outcome and asks nothing; X retried after two passes resolves
  harmlessly and charges nothing; the same UUID used by both parties makes two independent attempts, and the tick's deadline resolves
  only the holder's (RV-042 F-16).
- The other party's stop, and any stop while paused, stalled or binding, resolves `allowed` without touching the holder's drop marker
  (RV-042 F-17).
- A stop-check or interrupt from an old run, and an interrupt of turn T1 arriving after T2 began, change nothing; pi reports the abort of
  a turn whose notice was already seen (RV-042 F-18).
- A pause makes the holder's waiting notice wake `unneeded` but leaves the notice readable; a `no-effect` retry does not wake the
  paused session; ordinary mail still wakes (RV-042 F-19).

**The referee (§5, DEC-053, DEC-061, DEC-062).**
- Each fault code from the stub: start failure, timeout (killed, group reaped), non-zero exit, output over 64 KiB, bad JSON, bad shape,
  turn not a party, roles changed; three in a row end `faulted`; a good answer resets the count.
- Claims: an ask committed, the tick run before the effect: one run only; a duplicate answer for the same generation is dropped
  (RV-042 F-12).
- Restart: a generation outstanding with no claim is asked again; every live rally is asked once after start.
- A silent pass and a silent `over` are found by the 60 s timer in open, paused and stalled rallies, and a faulted binding is retried
  (RV-042 F-11).
- The referee gets exactly its path and the reference, in the worktree, and a reference outside the grammar is refused at open.
- A referee no longer registered after a restart, and a thread that cannot start, fault as `start-failed` and release the claim; a late
  answer for another generation is dropped; `POSTAL_REFEREE_foo` stops the broker (RV-042 F-21).
- Runner: stdout over 64 KiB, a stderr flood with idle stdout, a child that forks and exits leaving a pipe open, and a broker stop
  during a run all end within the deadline with the whole group killed and reaped; invalid UTF-8 is `bad-json` (RV-042 F-22).

**Ends and closing.**
- `rally-close` with text: one quiet final message, no pass or wake, ended `closed`; at the cap the whole close is refused; at the final
  pass there is one end, `closed` (RV-042 F-14).
- `rally-stop` by short ID; retirement and new runs of either party end `party-gone` in the same transaction (RV-042 F-13).
- A send that makes the final pass answers `turn: ended`, `reason: limit`, and no wake row exists (RV-042 F-20).
- A close whose answer was lost, retried after the rally ended and after a new rally opened, replays its result; the same ID with other
  content is `request-conflict`; a fresh close of an ended rally is `rally-ended`, of another's rally `no-such-rally` (RV-042 F-24).

**Surface.** Tool schemas and descriptions. A real stored turn notice and rally notice read through `inbox` on both sockets, `thread`,
`queues`, `tail` history and `ack`, not a client mock (RV-042 F-26). Tail rally events with and without `--from`, `--to`, `--project`
and `--json`, including a reused name, and a transition before a subscription (live-only) next to one after it (F-27, F-28). `rally-show`
on both sockets sees only what it may, and a large synthetic list is fitted with `more` (F-33). `status` by message ID is unchanged (F-25).

### The real run

Outside the gate, as the scope's closing check: a doctrine review between a Claude and a Codex session, opened with `doctrine-rv`,
runs to its end with no human input after the opening prompt. It also settles two plan verification items:

- whether a `Stop`-hook continuation starts a new turn ID in Claude and Codex (inq-20), and so resets the send cap;
- how often the early handover of DEC-056 makes turns pass, as the basis for any later debouncing.

Result (PHASE-18, PHASE-15): postal's part ran unattended, but each party asked its user once before acting on its turn (C-539, §1,
IDE-004). A refused stop's continuation keeps its turn ID in both harnesses, so refusals do not reset the cap. DEC-056's early
handover passed 1 of 2 turns early.

<!-- doctrine:section sec-11 -->
## 11. Code impact

| Path | Change |
|---|---|
| `broker/migrations/0006-rallies.sql` | new: `rallies`, `rally_parties`, message kinds and `rally` column, `launches.turn_at` (§3) |
| `broker/core/rally.lisp` | new, pure: §2's rules, open, rally mail, passes, drop conditions, stop attempts, answer parsing, notice words (§4, §7) |
| `broker/core/decide.lisp` | `decide-rally`; rally reads in requests; retirement and new-run bodies; inputs `referee-answered`, `rally-tick` (§4) |
| `broker/core/mail.lisp` | send and reply take the pair's rally: no wake, `:rally`, pass, cap exception, answer field; notices not replyable (§4) |
| `broker/core/protocol.lisp` | seven request types, field rules, grammars, error codes (§6) |
| `broker/core/events.lisp` | rally tail events (§6) |
| `broker/core/views.lisp` | `rally-show`, fitted under the answer bound (§6, §8) |
| `broker/store.lisp` | `read-rally-view`, `read-launch-rally`, new facts in `store-fact`; the notice branch in `read-inbox`, thread, queues and history reads (§3, §8) |
| `broker/broker.lisp` | `check-rallies` in the check loop; run claims in memory set in `commit-change`; `:ask-referee` in `carry-out`; request dispatch (§4, §5) |
| `broker/process-runner.lisp` | new: the program runner moved from `notifier.lisp`, with directory and output capture (§5) |
| `broker/notifier.lisp` | uses `process-runner.lisp` (§5) |
| `broker/referee.lisp` | new: run threads, answer input, stop and join (§5) |
| `broker/main.lisp` | `referees` from `POSTAL_REFEREE_*` (§5) |
| `broker/postal-broker.asd`, `broker/t/package.lisp` | the new files and test files |
| `client/tools.ts`, `client/protocol.ts` | three tools, request and answer types (§8) |
| `client/inbox-text.ts` | the two notice kinds (§8) |
| `client/rally-text.ts` | new: rally text shared by the tools and the CLI (§8) |
| `client/stop-attempt.ts` | new: the stop attempt, shared by the hook and pi (§7) |
| `broker/core/notification.lisp` | title "postal: rally notice" for a notice with no sender (§3) |
| `tsconfig.json`, `biome.json` | `referee/` in the TypeScript project, so typecheck and lint reach it (RV-042 F-31) |
| `cli/*.test.ts`, `client/*.test.ts`, `harness/**/*.test.ts`, `hook/*.test.ts` | tests of the above (§10) |
| `client/main-session.ts` | `Stop` and `Interrupt` events (§7) |
| `hook/postal-hook.ts` | the stop attempt and the interrupt report (§7) |
| `harness/claude/settings.json`, `harness/codex/hooks.json` | `Stop` entry (5 s timeout) and `Interrupt` entry (2 s) (§7, C-432) |
| `harness/pi/postal.ts` | `agent_before_settle` and `agent_settled` handlers (§7) |
| `cli/commands.ts`, `cli/format.ts` | `postal rally show`, `postal rally stop`; notice kinds in `thread`, `queues`, `tail`; rally event filters (§6, §8) |
| `referee/doctrine-rv.ts`, `referee/fixtures/` | new: the doctrine referee and its fixtures (§5) |
| `launcher/postal-launch.ts` | jj workspace root and project (§9) |
| `flake.nix` | `postal-referee-doctrine-rv` output; `jj` on the launcher wrapper's `PATH` and in the development shell (§5, §9) |
| `justfile` | `test-rally` in `test-parts`; `referee/*.test.ts` in `test-client`; `check-doctrine-contract` recipe (§5, §10) |
| `protocol/examples/` | valid and invalid examples per request, answer and refusal (§6) |
| `docs/` | brief §5 tool table, §6 "What wakes", Q16 with the rally exception; referee registration and the read-only rule (DEC-062) |
| `tests/` | end-to-end rally, launcher jj tests (§10) |

### Records this design changes

DEC-038 (socket and request table: seven rows) and DEC-040 (tail events) are extended by DEC-063, not superseded; each records it
(RV-050 F-10). RSK-001 is amended (rallies and referees). The scope's Risks section and DEC-045's "design, not code" wording are
refreshed from this design (RV-041 F-7, RV-050). IMP-538 (doctrine) names the meaning of `awaiting`.

<!-- doctrine:section sec-8 -->
## 8. Surface

DEC-063 fixes the surface; this section says where each piece lives.

### Agent tools

`client/tools.ts`'s `TOOLS` gains three entries, which the MCP server (`mcp/server.ts`) and pi (`harness/pi/postal.ts`) both register
from that one list, as they do the seven existing tools:

| Tool | Request | Input | Result text |
|---|---|---|---|
| `postal_rally_open` | `rally-open` | `with`, `limit?`, `referee?`, `ref?`, `mine?`, `theirs?` | the rally ID and its state; for binding, that the outcome comes as a notice |
| `postal_rally_close` | `rally-close` | `rally`, `text?` | how it ended |
| `postal_rally_show` | `rally-show` | `rally?` | one block per rally: state, round, holder, labels, referee and reference, fault |

`postal_rally_open`'s description carries the rules an agent needs, once:

> Start a rally with one other agent: the broker then keeps whose turn it is and wakes that agent, until the rally ends. Inside a rally
> the turn, not the message type, decides who is woken: a message wakes nobody by itself. Without a referee, your first message to the
> other agent in your turn passes the turn and wakes it. With a referee (e.g. `doctrine-rv` with `RV-042`, and the two role labels of
> the ledger), the referee says whose turn it is; act in its system, and the turn passes when it says so. While you hold the turn,
> stopping is refused up to three times; to reach the human, say so and stop. The rally ends when the referee says it is over, when
> either agent closes it, when the human stops it, or after `limit` round trips (20 at most). Open rallies with fresh sessions where you
> can: every wake of a large session that has been idle costs its whole context.

The other two descriptions point to it. `postal_send`'s and `postal_reply`'s descriptions add one sentence: inside a rally, the turn
decides who is woken (see `postal_rally_open`).

### Inbox text

The broker's reads learn the two kinds before any client does. `read-inbox` (`broker/store.lisp:378`) builds a letter for kind
`message` and a stranded notice for anything else today; it gains a third branch, a `rally-notice` view (`core/mail.lisp`) with the
delivery and message IDs, the kind (`turn-notice` or `rally-notice`), the rally ID, the stored text and `sent_at`, and no sender. Its
inbox object is `{kind, delivery, message, rally, text, sent_at}`. The human's views do the same: `thread` and `queues` rows, and the
project of a notice in `*other-project-sql*`, take the rally's stored project (`rallies.project`, fixed at open) where a stranded notice takes the retired
launch's. `tail` history reads it as a message row of its kind. `cli/format.ts` renders the kind in `thread`, `queues` and `tail`.

`client/inbox-text.ts` renders two new kinds. A turn notice and a rally notice show their stored text as it is, between the usual begin
and end lines, marked as from postal rather than from an agent, as a stranded notice is. Neither can be replied to; the inbox says to
acknowledge them with `postal_ack`.

### The human's CLI

`postal rally show [R]` and `postal rally stop R`, in SL-007's CLI (`cli/commands.ts`, `cli/format.ts`) on the shared client, with short
IDs (DEC-039). `show` prints
one block per rally in the form of `rally-show`'s object, with an 8-character short ID; `stop` prints `rally <id8> ended <reason>`. The
agent's `postal_rally_show` text uses the full rally ID, so it can be passed to `postal_rally_close`. Tail lines show a rally without a
referee as `-`; their exact form is `cli/format.ts`'s.

### Status

`status` stays what it is: the state of one message, by its ID, on both sockets. It does not list rallies. The rally summary is
`rally-show`: `postal_rally_show` for an agent, `postal rally show` for the human, one block per rally:

```text
rally 3f9a21c0 open  round 4/20  postal.15 (responder, holds, 0:42)  postal.17 (raiser, 10:10)  doctrine-rv RV-042
rally 7c01d4e2 stalled  round 2/20  postal.21 (holds, 31:05)  postal.22 (0:12)  no referee
```

Each party shows its label, whether it holds the turn, and its time since its last turn start (DEC-060). A fault shows as
`fault <code>` after the referee. `--json` prints `rally-show`'s answer as it is. The human's list is bounded like SL-007's other views:
the broker fits as many rally objects as stay under the 960 KiB answer bound, oldest live first, and sets `more` when it left some out;
the CLI says so (DEC-023).

### Tail

As §6: one event per rally fact the human sees, each with the referee and reference so `doctrine review show RV-042` gives the detail,
and with the filter fields §6 defines.

<!-- doctrine:section sec-9 -->
## 9. The launcher: jj workspaces

DEC-055 needs `launches.worktree` to be the root of the workspace an agent works in, because the referee runs there and the open check
compares it. `projectAndWorktree` (`launcher/postal-launch.ts:275`) asks git. That is right for a git worktree and for a colocated jj
workspace, whose `.git` git understands. In a non-colocated jj workspace git finds no repository, and the launcher falls back to the
current directory for both values: the worktree is wherever the launch started, maybe a subdirectory, and the project is its basename.

The new order, in one function:

1. `git rev-parse --show-toplevel --git-common-dir`, as now. Success: as now.
2. Git finds no repository: `jj workspace root`. Success: the worktree is its output. The project comes from the repository the
   workspace belongs to. `<root>/.jj/repo` is a directory in the main workspace, and in a secondary one a file holding a path to the
   main workspace's `.jj/repo`, which may be relative (DEC-055's evidence: `../../orrery/.jj/repo`). A relative path is resolved against
   `<root>/.jj`, never the launch directory; the result is made canonical (`realpath`) and must be a directory. The main workspace is
   its grandparent, and the project is that directory's basename, as the git branch takes the basename of the common directory's parent.
3. `jj` is not installed (`ENOENT`), or reports that the directory is in no jj workspace (its "There is no jj repo" error): the current
   directory for both, as now.

Every other outcome refuses the registration, as the git branch already does for anything but "not a git repository": a `jj` that times
out, ends on a signal, exits with another error, prints no single absolute path, or a `.jj/repo` pointer that is unreadable or resolves to
no directory. A launch must never record an invented worktree, because the referee runs there.

`jj` runs with the same time limit as `git` (`ask`), and git's clean environment without any `GIT_*` variable, with `LC_ALL=C`; jj has
no `GIT_DIR`-like variable. "In no jj workspace" means stderr starting `Error: There is no jj repo`. Output with a control character, or
that is not one absolute path, refuses, as does an empty `.jj/repo` file. The launcher needs `jj` at run time, on the host, before any
jail: `flake.nix` appends it last to the launcher wrapper's `PATH`, so the host's own tools win, and puts it in the development shell. A directory in no
repository at all keeps today's behaviour. This also fixes today's wrong project for a non-colocated workspace, which registers under its
directory's basename.

Tests in `tests/launcher.test.ts` build a throwaway jj repository with a secondary non-colocated workspace, read the pointer jj actually
wrote, and check both values from the root and from a subdirectory, for the main and the secondary workspace (same project), and for a
colocated one. A stub `jj` on `PATH` covers the failure matrix: absent, outside a workspace, other error, hang, signal, malformed output,
and a pointer to nothing; only the first two fall back. `jj` joins the development shell in `flake.nix`, so the tests always run in the gate.

