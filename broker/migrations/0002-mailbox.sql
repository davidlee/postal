create table messages (
  id        uuid primary key,                     -- minted by the broker before decide, so decide stays pure
  kind      text not null check (kind in ('message', 'stranded-notice')),
  sender    text references launches (id),       -- null for a notice: it is from postal
  text      text,                                 -- null for a notice; the inbox words it
  quiet     boolean not null default false,       -- the sender's intent; nothing reads it before step 5
  follows   uuid references messages (id),
  notice_of uuid references messages (id),        -- the message that was stranded
  sent_at   timestamptz not null default now(),
  check ((kind = 'message' and sender is not null and text is not null and notice_of is null)
      or (kind = 'stranded-notice' and sender is null and text is null and notice_of is not null))
);
create table deliveries (
  id        uuid primary key,
  message   uuid not null references messages (id),
  recipient text not null references launches (id)
);
create index deliveries_by_recipient on deliveries (recipient);
create table acknowledgements (delivery uuid primary key references deliveries (id), at timestamptz not null default now());
create table strandings       (delivery uuid primary key references deliveries (id), at timestamptz not null default now());

create view pending_deliveries as
  select d.* from deliveries d
  where not exists (select 1 from acknowledgements a where a.delivery = d.id)
    and not exists (select 1 from strandings s where s.delivery = d.id);

create table claims (                              -- one row per launch; cleared by a new run or conversation
  launch text primary key references launches (id),
  role text, refs text[] not null default '{}', summary text,
  conversation text not null, claimed_at timestamptz not null default now());

create table requests (                            -- retries replay the first result (DEC-021)
  launch text not null references launches (id),
  id uuid not null,
  type text not null,
  content jsonb not null,                          -- the request without its id and type, as received
  result jsonb not null,
  primary key (launch, id));
