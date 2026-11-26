create table school_report_card_schedule (
 school_id uuid not null,
 card_id uuid not null,
 schedule_revision bigint not null default 1 check(schedule_revision between 1 and 9007199254740991),
 card_version bigint not null,
 expected_review_revision bigint not null check(expected_review_revision between 0 and 9007199254740990),
 publish_at timestamptz not null,
 author_subject varchar(255) not null,
 state varchar(12) not null default 'PENDING' check(state in ('PENDING','RELEASED','CANCELLED','BLOCKED')),
 processed_at timestamptz,
 primary key(school_id,card_id),
 foreign key(school_id,card_id,card_version) references school_report_card_revision(school_id,card_id,version),
 check((state='PENDING')=(processed_at is null))
);
create index report_card_schedule_due on school_report_card_schedule(school_id,publish_at,card_id) where state='PENDING';
alter table school_report_card_schedule enable row level security;
alter table school_report_card_schedule force row level security;
create policy report_card_schedule_tenant on school_report_card_schedule
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on school_report_card_schedule to edu_app;
grant update(schedule_revision,card_version,expected_review_revision,publish_at,author_subject,state,processed_at) on school_report_card_schedule to edu_app;
