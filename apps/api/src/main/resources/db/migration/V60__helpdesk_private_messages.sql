create table helpdesk_ticket_message (
 school_id uuid not null,
 ticket_id uuid not null,
 id uuid not null,
 seq bigint not null check(seq between 1 and 1000),
 author_subject varchar(255) not null,
 author_kind varchar(12) not null check(author_kind in ('MEMBER','SUPPORT')),
 operation_id uuid not null,
 body varchar(2400) not null check(length(trim(body))>0),
 created_at timestamptz not null default clock_timestamp(),
 primary key(school_id,ticket_id,seq),
 unique(school_id,ticket_id,id),
 unique(school_id,ticket_id,author_subject,operation_id),
 foreign key(school_id,ticket_id) references helpdesk_ticket(school_id,id),
 foreign key(school_id,author_subject) references school_membership(school_id,subject)
);
alter table helpdesk_ticket_message enable row level security;
alter table helpdesk_ticket_message force row level security;
create policy helpdesk_message_tenant on helpdesk_ticket_message
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on helpdesk_ticket_message to edu_app;
