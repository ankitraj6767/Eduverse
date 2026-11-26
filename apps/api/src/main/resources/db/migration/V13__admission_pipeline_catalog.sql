alter table role_permission drop constraint role_permission_permission_check;
alter table role_permission add constraint role_permission_permission_check
    check (permission in ('students.read','students.create','students.update','students.guardians.manage',
        'schools.brand.configure','schools.roles.manage','schools.modules.manage','academics.read','academics.manage',
        'academics.class-staff.manage','attendance.read','attendance.manage','admissions.read','admissions.configure'));

create table admission_pipeline (
    school_id uuid not null references school(id),
    id uuid not null,
    label varchar(100) not null,
    created_at timestamptz not null default now(),
    primary key(school_id,id)
);
create table admission_stage (
    school_id uuid not null,
    pipeline_id uuid not null,
    stage_key varchar(24) not null check(stage_key ~ '^[a-z][a-z0-9-]{0,23}$'),
    label varchar(100) not null,
    entry_point boolean not null,
    outcome varchar(16) not null check(outcome in ('OPEN','ADMITTED','REJECTED','WITHDRAWN')),
    sort_order smallint not null check(sort_order between 0 and 23),
    primary key(school_id,pipeline_id,stage_key),
    foreign key(school_id,pipeline_id) references admission_pipeline(school_id,id),
    unique(school_id,pipeline_id,sort_order),
    check(not entry_point or outcome='OPEN')
);
create unique index admission_pipeline_entry on admission_stage(school_id,pipeline_id) where entry_point;
create table admission_transition (
    school_id uuid not null,
    pipeline_id uuid not null,
    from_stage varchar(24) not null,
    to_stage varchar(24) not null,
    primary key(school_id,pipeline_id,from_stage,to_stage),
    foreign key(school_id,pipeline_id,from_stage) references admission_stage(school_id,pipeline_id,stage_key),
    foreign key(school_id,pipeline_id,to_stage) references admission_stage(school_id,pipeline_id,stage_key),
    check(from_stage<>to_stage)
);
do $$
declare relation text;
begin
    foreach relation in array array['admission_pipeline','admission_stage','admission_transition'] loop
        execute format('alter table %I enable row level security',relation);
        execute format('alter table %I force row level security',relation);
        execute format(
            'create policy school_admissions on %I for all using (
                school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid
             ) with check (
                school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid
             )',relation);
        execute format('grant select,insert on %I to edu_app',relation);
    end loop;
end $$;
