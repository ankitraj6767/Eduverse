-- Internal evidence storage only; no module or permission catalog entry and
-- no runtime grants, endpoints, eligibility readers, domain writes or audits.
-- Activation must first satisfy ENROLLMENT_TRANSITION_GATES.md.
create table school_withdrawal_intent (
    school_id uuid not null,
    student_id uuid not null,
    id uuid not null,
    scope varchar(9) not null check(scope in ('PLACEMENT','SCHOOL')),
    scope_key uuid not null,
    year_id uuid,
    class_id uuid,
    primary key(school_id,student_id,id),
    unique(school_id,student_id,id,scope,scope_key),
    foreign key(school_id,student_id) references student(school_id,id),
    foreign key(school_id,year_id,student_id,class_id)
        references student_placement(school_id,year_id,student_id,class_id),
    check((scope='SCHOOL' and year_id is null and class_id is null and scope_key=student_id)
        or (scope='PLACEMENT' and year_id is not null and class_id is not null and scope_key=year_id))
);

-- Replacement intent IDs are allowed. Each intent has an exact, chained
-- revision history. Current-version and competing-intent checks remain
-- future transactional activation gates, not a claim of current eligibility.
create table school_withdrawal_intent_revision (
    school_id uuid not null,
    student_id uuid not null,
    intent_id uuid not null,
    revision bigint not null check(revision between 1 and 9007199254740991),
    prior_revision bigint,
    author_subject varchar(255) not null check(length(btrim(author_subject))>0),
    reviewed_on date not null check(isfinite(reviewed_on)),
    reviewed_timezone varchar(64) not null check(length(btrim(reviewed_timezone))>0),
    recorded_at timestamptz not null check(isfinite(recorded_at)),
    effective_on date not null check(isfinite(effective_on)),
    effective_onset timestamptz not null check(isfinite(effective_onset)),
    primary key(school_id,student_id,intent_id,revision),
    unique(school_id,student_id,intent_id,revision,author_subject,reviewed_on,reviewed_timezone,recorded_at),
    foreign key(school_id,student_id,intent_id)
        references school_withdrawal_intent(school_id,student_id,id),
    foreign key(school_id,student_id,intent_id,prior_revision)
        references school_withdrawal_intent_revision(school_id,student_id,intent_id,revision),
    check((revision=1 and prior_revision is null)
        or (revision>1 and prior_revision is not null and prior_revision=revision-1)),
    check((recorded_at at time zone reviewed_timezone)::date=reviewed_on),
    check(effective_on>reviewed_on and effective_onset>recorded_at
        and (effective_onset at time zone reviewed_timezone)::date=effective_on)
);
-- The onset is an exact stored instant, not a later recomputation. Validation
-- of the first possible instant of the day, configured year bounds, current
-- authority, current zone and school clock belongs to the future service.

create table school_withdrawal_approval_evidence (
    school_id uuid not null,
    student_id uuid not null,
    intent_id uuid not null,
    id uuid not null,
    scope varchar(9) not null,
    scope_key uuid not null,
    intent_revision bigint not null,
    author_subject varchar(255) not null,
    reviewed_on date not null,
    reviewed_timezone varchar(64) not null,
    intent_recorded_at timestamptz not null,
    reviewer_subject varchar(255) not null check(length(btrim(reviewer_subject))>0),
    approved_at timestamptz not null check(isfinite(approved_at)),
    primary key(school_id,student_id,intent_id),
    unique(school_id,id),
    -- Different placement and school scopes remain independent. Two drafts
    -- for the same exact scope cannot both become terminal evidence.
    unique(school_id,student_id,scope,scope_key),
    foreign key(school_id,student_id,intent_id,scope,scope_key)
        references school_withdrawal_intent(school_id,student_id,id,scope,scope_key),
    foreign key(school_id,student_id,intent_id,intent_revision,author_subject,reviewed_on,reviewed_timezone,intent_recorded_at)
        references school_withdrawal_intent_revision
            (school_id,student_id,intent_id,revision,author_subject,reviewed_on,reviewed_timezone,recorded_at),
    check(reviewer_subject<>author_subject),
    check(approved_at>=intent_recorded_at and (approved_at at time zone reviewed_timezone)::date=reviewed_on)
);

alter table school_withdrawal_intent enable row level security;
alter table school_withdrawal_intent force row level security;
create policy withdrawal_intent_tenant on school_withdrawal_intent
    using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
alter table school_withdrawal_intent_revision enable row level security;
alter table school_withdrawal_intent_revision force row level security;
create policy withdrawal_revision_tenant on school_withdrawal_intent_revision
    using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
alter table school_withdrawal_approval_evidence enable row level security;
alter table school_withdrawal_approval_evidence force row level security;
create policy withdrawal_approval_tenant on school_withdrawal_approval_evidence
    using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);

-- The application cannot even read or append these rows. No backfill. A
-- migration/owner fixture can exercise structure but is not an application
-- writer. Before runtime grants, install proven append-only and concurrent
-- review guards; owner-only storage is not a complete lifecycle invariant.
revoke all on school_withdrawal_intent,school_withdrawal_intent_revision,
    school_withdrawal_approval_evidence from public,edu_app;
