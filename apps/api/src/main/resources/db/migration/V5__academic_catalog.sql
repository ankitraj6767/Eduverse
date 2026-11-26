alter table role_permission drop constraint role_permission_permission_check;
alter table role_permission add constraint role_permission_permission_check
    check (permission in ('students.read','students.create','schools.brand.configure','schools.roles.manage',
        'academics.read','academics.manage'));

create table academic_year (
    school_id uuid not null references school(id),
    id uuid not null,
    label varchar(100) not null,
    starts_on date not null,
    ends_on date not null check (ends_on >= starts_on),
    primary key (school_id,id),
    unique (school_id,label)
);

create table academic_class (
    school_id uuid not null,
    year_id uuid not null,
    id uuid not null,
    label varchar(100) not null,
    section varchar(80) not null,
    foreign key (school_id,year_id) references academic_year(school_id,id),
    primary key (school_id,id),
    unique (school_id,year_id,label,section)
);
alter table academic_year enable row level security;
alter table academic_year force row level security;
create policy year_access on academic_year for all using
    (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid);
alter table academic_class enable row level security;
alter table academic_class force row level security;
create policy class_access on academic_class for all using
    (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on academic_year,academic_class to edu_app;
