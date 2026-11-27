insert into school_module_catalog(module_key,default_enabled) values ('report_availability',false);

-- Historic versions never acquire a notice, even on an intentional re-release.
alter table school_report_card_revision add column signal_eligible boolean not null default false;
alter table school_report_card_revision alter column signal_eligible set default true;

-- First accepted release reservation even if the policy was off or no safe recipient set existed.
-- No actor or content is stored on a suppressed release.
create table school_report_release_signal (
    school_id uuid not null,
    card_id uuid not null,
    report_version bigint not null,
    opt_in_revision bigint check(opt_in_revision>0),
    captured_at timestamptz not null,
    primary key(school_id,card_id,report_version),
    foreign key(school_id,card_id,report_version) references school_report_card_revision(school_id,card_id,version)
);
alter table school_report_release_signal enable row level security;
alter table school_report_release_signal force row level security;
create policy report_signal_tenant on school_report_release_signal
    using (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on school_report_release_signal to edu_app;

create table school_report_signal_recipient (
    school_id uuid not null,
    card_id uuid not null,
    report_version bigint not null,
    recipient_kind varchar(8) not null check(recipient_kind in ('LEARNER','GUARDIAN')),
    recipient_subject varchar(255) not null,
    link_at timestamptz not null,
    primary key(school_id,card_id,report_version,recipient_kind,recipient_subject),
    foreign key(school_id,card_id,report_version) references school_report_release_signal(school_id,card_id,report_version),
    foreign key(school_id,recipient_subject) references school_membership(school_id,subject)
);
create index report_signal_recipient_own
    on school_report_signal_recipient(school_id,recipient_subject,recipient_kind,card_id,report_version);
alter table school_report_signal_recipient enable row level security;
alter table school_report_signal_recipient force row level security;
create policy report_signal_read_own on school_report_signal_recipient for select
    using (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid
        and recipient_subject=nullif(current_setting('eduverse.report_signal_subject',true),''));
create policy report_signal_capture_tenant on school_report_signal_recipient for insert
    with check (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on school_report_signal_recipient to edu_app;

alter table school_report_card_review add column signal_version bigint,
    add constraint report_signal_matches_current_release check (
      signal_version is null or (released_version is not null and signal_version=released_version)),
    add constraint report_current_signal_fk foreign key(school_id,card_id,signal_version)
      references school_report_release_signal(school_id,card_id,report_version);
grant update(signal_version) on school_report_card_review to edu_app;
