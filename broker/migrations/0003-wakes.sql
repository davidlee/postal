alter table launches
  add column turn     text,                                          -- null: unknown, so no cap applies
  add column sends    integer not null default 0,                    -- counted sends of this turn
  add column send_cap integer check (send_cap between 1 and 1000);   -- null: the default
alter table deliveries add column reply_to uuid references deliveries (id);
update deliveries d set reply_to = (r.content->>'delivery')::uuid    -- replies from before this migration
  from requests r
  where r.type = 'reply' and d.message = (r.result->>'message')::uuid;
create index deliveries_by_reply_to on deliveries (reply_to) where reply_to is not null;
create or replace view pending_deliveries as                         -- the same text; d.* now has reply_to
  select d.* from deliveries d
  where not exists (select 1 from acknowledgements a where a.delivery = d.id)
    and not exists (select 1 from strandings s where s.delivery = d.id);

create table hints (                                                 -- one row for each attempt; never pruned in v0.1
  number     bigint generated always as identity,                    -- the order: a clock can go back
  id         uuid primary key,                                       -- also the ID of the wake on the wire
  launch     text not null references launches (id),
  started_at timestamptz not null default now(),
  outcome    text check (outcome in ('requested', 'no-effect', 'uncertain')),   -- null: no result yet
  ended_at   timestamptz,
  reason     text,                                                   -- the adapter's, or the broker's own when it ends the hint; null with 'requested'
  check ((outcome is null) = (ended_at is null))
);
create unique index one_attempt_per_launch on hints (launch) where outcome is null;
create index hints_by_launch on hints (launch, number);

create table wakes (                                                 -- one row for each delivery that should wake
  delivery uuid primary key references deliveries (id),
  status   text not null default 'waiting' check (status in
           ('waiting', 'attempting', 'requested', 'failed', 'uncertain', 'unneeded')),
  attempts integer not null default 0,
  hint     uuid references hints (id),                               -- the last one that covered it
  seen_at  timestamptz                                               -- null: not seen
);
create index wakes_by_hint on wakes (hint);
create index open_wakes on wakes (delivery) where seen_at is null or status = 'attempting';
