create table launches (
  id              text primary key,
  registered_at   timestamptz not null default now(),  -- first registration; a new run leaves it
  retired_at      timestamptz,
  boot            uuid not null,                       -- these three and the pid in the ID name the process
  pid_namespace   bigint not null,
  start_ticks     bigint not null,
  run             uuid not null,
  project         text not null,
  worktree        text not null,
  harness         text not null,
  confinement     text not null check (confinement in ('jailed', 'unjailed')),
  conversation    text,
  conversation_at timestamptz,                         -- last change, not last report
  check ((conversation is null) = (conversation_at is null))
);
