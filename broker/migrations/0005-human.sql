create table addresses (
  id text primary key                                               -- 'human', or a launch ID
);
insert into addresses (id) select id from launches;                   -- every existing launch, first
insert into addresses (id) values ('human');

alter table launches   add constraint launches_id_fkey foreign key (id) references addresses (id);
alter table messages   drop constraint messages_sender_fkey,
                       add constraint messages_sender_fkey foreign key (sender) references addresses (id);
alter table deliveries drop constraint deliveries_recipient_fkey,
                       add constraint deliveries_recipient_fkey foreign key (recipient) references addresses (id);
alter table requests   drop constraint requests_launch_fkey;
alter table requests   rename column launch to address;
alter table requests   add constraint requests_address_fkey foreign key (address) references addresses (id);

alter table launches add column cap_override integer check (cap_override between 1 and 1000);  -- null: none (DEC-042)

create index messages_by_sender  on messages (sender);          -- thread, status prefixes (DEC-039)
create index messages_by_sent_at on messages (sent_at);         -- tail history, thread order
create index acknowledgements_by_at on acknowledgements (at);   -- tail history
create index hints_by_started_at on hints (started_at);         -- tail history
