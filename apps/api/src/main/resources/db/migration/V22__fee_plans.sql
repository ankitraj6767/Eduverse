alter table role_permission drop constraint role_permission_permission_check;
alter table role_permission add constraint role_permission_permission_check
    check (permission in ('students.read','students.create','students.update','students.guardians.manage',
        'schools.brand.configure','schools.roles.manage','schools.modules.manage','academics.read','academics.manage',
        'academics.class-staff.manage','attendance.read','attendance.manage','admissions.read','admissions.configure',
        'admissions.intake','admissions.transition','admissions.decide','admissions.enroll','admissions.documents.manage',
        'fees.read','fees.manage'));

create table fee_plan (
    school_id uuid not null,
    id uuid not null,
    year_id uuid not null,
    class_id uuid,
    label varchar(100) not null,
    currency char(3) not null check(currency ~ '^[A-Z]{3}$'),
    published boolean not null default false,
    revision bigint not null default 0 check(revision between 0 and 9007199254740991),
    primary key(school_id,id),
    unique(school_id,year_id,label),
    foreign key(school_id,year_id) references academic_year(school_id,id),
    foreign key(school_id,year_id,class_id) references academic_class(school_id,year_id,id)
);
create table fee_plan_line (
    school_id uuid not null,
    plan_id uuid not null,
    position smallint not null check(position between 1 and 20),
    label varchar(100) not null,
    amount_minor bigint not null check(amount_minor between 1 and 10000000000),
    due_on date not null,
    primary key(school_id,plan_id,position),
    foreign key(school_id,plan_id) references fee_plan(school_id,id)
);
do $$
declare relation text;
begin
    foreach relation in array array['fee_plan','fee_plan_line'] loop
        execute format('alter table %I enable row level security',relation);
        execute format('alter table %I force row level security',relation);
        execute format(
            'create policy school_fee_plan_data on %I for all using (
                school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid
             ) with check (
                school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid
             )',relation);
        execute format('grant select,insert on %I to edu_app',relation);
    end loop;
end $$;
grant update(published,revision) on fee_plan to edu_app;
