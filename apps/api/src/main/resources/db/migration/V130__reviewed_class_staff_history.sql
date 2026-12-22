-- Class staff revision history survives deletion of the current assignment.
-- No backfill: revision zero is the live state before the first participating write.
-- Quiesce all previous writer binaries BEFORE V130 code/migration rollout.
-- Reviewed endpoint is separately default-off until rollout verification.
create table class_staff_transition (
    school_id uuid not null,
    year_id uuid not null,
    class_id uuid not null,
    subject varchar(255) not null,
    revision bigint not null check (revision between 1 and 9007199254740991),
    predecessor_revision bigint,
    before_state varchar(6) not null check (before_state in ('ABSENT','VIEW','MARK')),
    after_state varchar(6) not null check (after_state in ('ABSENT','VIEW','MARK')),
    primary key (school_id,year_id,class_id,subject,revision),
    unique (school_id,year_id,class_id,subject,revision,after_state),
    foreign key (school_id,year_id,class_id) references academic_class(school_id,year_id,id),
    foreign key (school_id,subject) references school_membership(school_id,subject),
    check (before_state <> after_state),
    check ((revision=1 and predecessor_revision is null) or
           (revision>1 and predecessor_revision is not null and predecessor_revision=revision-1)),
    foreign key (school_id,year_id,class_id,subject,predecessor_revision,before_state)
        references class_staff_transition(school_id,year_id,class_id,subject,revision,after_state)
);

create table class_staff_reviewed_operation (
    school_id uuid not null,
    operation_id uuid not null check (operation_id <> '00000000-0000-0000-0000-000000000000'::uuid),
    year_id uuid not null,
    class_id uuid not null,
    subject varchar(255) not null,
    result_revision bigint not null,
    issuer_subject varchar(255) not null,
    primary key (school_id,operation_id),
    unique (school_id,year_id,class_id,subject,result_revision),
    foreign key (school_id,year_id,class_id,subject,result_revision)
        references class_staff_transition(school_id,year_id,class_id,subject,revision),
    foreign key (school_id,issuer_subject) references school_membership(school_id,subject)
);
alter table class_staff_transition enable row level security;
alter table class_staff_transition force row level security;
create policy class_staff_transition_scope on class_staff_transition for all
    using (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
alter table class_staff_reviewed_operation enable row level security;
alter table class_staff_reviewed_operation force row level security;
create policy class_staff_operation_scope on class_staff_reviewed_operation for all
    using (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on class_staff_transition,class_staff_reviewed_operation to edu_app;
