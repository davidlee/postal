create table rallies (
  id                  uuid primary key,                       -- minted before decide, like message IDs
  opened_at           timestamptz not null default now(),
  state               text not null check (state in ('binding', 'open', 'paused', 'stalled', 'ended')),
  referee             text,                                   -- registry name (DEC-054), null: no referee
  reference           text,                                   -- e.g. 'RV-037' (DEC-062)
  worktree            text,                                   -- where the referee runs (DEC-055), null without one
  project             text not null,                          -- both parties' project at open, fixed
  round_limit         integer not null check (round_limit >= 1),
  passes              integer not null default 0,             -- turn passes, ended at 2 * round_limit
  holder              text references launches (id),
  -- the hold: reset at each turn pass
  hold_started_at     timestamptz,
  notice              uuid references deliveries (id),        -- N, the latest turn notice to the holder
  notice_at           timestamptz,                            -- N's time, or the open itself for a first hold with no notice
  stop_allowed_at     timestamptz,                            -- a stop attempt of the holder resolved hold:false
  refusals            integer not null default 0,             -- DEC-058, per hold
  nudges              integer not null default 0,             -- DEC-059, per hold
  -- the referee: generations order runs (DEC-058), runs in flight are memory only (DEC-061)
  asked_generation    bigint not null default 0,
  answered_generation bigint not null default 0,
  answered_at         timestamptz,                            -- last answer or fault, the 60 s timer (DEC-048)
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

create table rally_parties (
  rally        uuid not null references rallies (id),
  launch       text not null references launches (id),
  opener       boolean not null,
  label        text,                                   -- role label (DEC-049), null without a referee
  live         boolean not null default true,          -- false once the rally ends: carries the index below
  last_act_at  timestamptz,                            -- last rally message, report-turn or stop attempt (DEC-059 c)
  primary key (rally, launch)
);
create unique index one_live_rally_per_launch on rally_parties (launch) where live;   -- DEC-050
create unique index one_opener_per_rally on rally_parties (rally) where opener;

create table stop_attempts (
  id          uuid not null,                           -- the hook's attempt ID (DEC-058)
  launch      text not null references launches (id),  -- IDs are per launch
  rally       uuid not null references rallies (id),
  hold        integer not null,                        -- the rally's passes when it began: the hold it belongs to
  generation  bigint,                                  -- its target, null without a referee
  started_at  timestamptz not null default now(),      -- the tick's deadline case
  outcome     text check (outcome in ('refused', 'allowed')),  -- null: unresolved
  primary key (launch, id)
);
create index stop_attempts_by_rally on stop_attempts (rally, launch);

alter table messages drop constraint messages_check,
  drop constraint messages_kind_check,
  add constraint messages_kind_check check (kind in ('message', 'stranded-notice', 'turn-notice', 'rally-notice')),
  add column rally uuid references rallies (id),              -- rally mail and rally notices, null otherwise
  add constraint messages_check check (
       (kind = 'message'         and sender is not null and text is not null and notice_of is null)
    or (kind = 'stranded-notice' and sender is null and text is null and notice_of is not null and rally is null)
    or (kind in ('turn-notice', 'rally-notice')
                                 and sender is null and text is not null and notice_of is null and rally is not null));
create index messages_by_rally on messages (rally) where rally is not null;
alter table launches add column turn_at timestamptz;          -- last turn start (DEC-059 b, c, DEC-060)
