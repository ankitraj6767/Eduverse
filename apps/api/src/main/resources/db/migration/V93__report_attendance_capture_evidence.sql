-- Future report drafts only. Nothing is populated from legacy aggregate counts.
create table school_report_attendance_evidence (
    school_id uuid not null,
    card_id uuid not null,
    report_version bigint not null,
    format_version smallint not null default 1 check(format_version=1),
    term_start date not null,
    term_end date not null,
    captured_at timestamptz not null,
    salt uuid not null,
    digest bytea not null check(octet_length(digest)=32),
    primary key(school_id,card_id,report_version),
    foreign key(school_id,card_id,report_version) references school_report_card_revision(school_id,card_id,version),
    check(term_end-term_start between 0 and 365)
);
alter table school_report_attendance_evidence enable row level security;
alter table school_report_attendance_evidence force row level security;
create policy report_attendance_evidence_tenant on school_report_attendance_evidence
    using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on school_report_attendance_evidence to edu_app;

-- Exact already-known learner/placement lookup; no roster scan required.
create index class_attendance_report_source on class_attendance(school_id,year_id,class_id,student_id,session_date);
