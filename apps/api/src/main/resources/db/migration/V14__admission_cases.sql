alter table role_permission drop constraint role_permission_permission_check;
alter table role_permission add constraint role_permission_permission_check
    check (permission in ('students.read','students.create','students.update','students.guardians.manage',
        'schools.brand.configure','schools.roles.manage','schools.modules.manage','academics.read','academics.manage',
        'academics.class-staff.manage','attendance.read','attendance.manage','admissions.read','admissions.configure',
        'admissions.intake','admissions.transition','admissions.decide'));

create table admission_case (
    school_id uuid not null,
    id uuid not null,
    pipeline_id uuid not null,
    reference varchar(40) not null,
    applicant_name varchar(160) not null,
    stage_key varchar(24) not null,
    revision bigint not null default 0 check(revision between 0 and 9007199254740991),
    primary key(school_id,id),
    unique(school_id,reference),
    foreign key(school_id,pipeline_id,stage_key) references admission_stage(school_id,pipeline_id,stage_key)
);
create table admission_case_history (
    school_id uuid not null,
    case_id uuid not null,
    revision bigint not null check(revision >= 0),
    actor_subject varchar(255) not null,
    previous_stage varchar(24),
    next_stage varchar(24) not null,
    occurred_at timestamptz not null default now(),
    primary key(school_id,case_id,revision),
    foreign key(school_id,case_id) references admission_case(school_id,id)
);
do $$
declare relation text;
begin
    foreach relation in array array['admission_case','admission_case_history'] loop
        execute format('alter table %I enable row level security',relation);
        execute format('alter table %I force row level security',relation);
        execute format(
            'create policy admissions_case_access on %I for all using (
                school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid
             ) with check (
                school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid
             )',relation);
        execute format('grant select,insert on %I to edu_app',relation);
    end loop;
end $$;
grant update(stage_key,revision) on admission_case to edu_app;
