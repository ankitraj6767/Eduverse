create table school (
    id uuid primary key,
    slug varchar(63) not null unique check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
    display_name varchar(160) not null,
    brand_color varchar(7) not null check (brand_color ~ '^#[0-9A-Fa-f]{6}$'),
    timezone varchar(64) not null,
    locale varchar(35) not null,
    public_enabled boolean not null default false,
    active boolean not null default true
);
create table school_membership (
    school_id uuid not null references school(id),
    subject varchar(255) not null,
    active boolean not null default true,
    primary key (school_id, subject)
);
create index membership_by_subject on school_membership(subject, school_id) where active;
create table school_role (
    school_id uuid not null references school(id),
    id uuid not null,
    label varchar(100) not null,
    primary key (school_id, id),
    unique (school_id, label)
);
create table role_permission (
    school_id uuid not null,
    role_id uuid not null,
    permission varchar(80) not null check (permission in ('students.read','students.create')),
    foreign key (school_id, role_id) references school_role(school_id,id),
    primary key (school_id, role_id, permission)
);
create table membership_role (
    school_id uuid not null,
    subject varchar(255) not null,
    role_id uuid not null,
    foreign key (school_id, subject) references school_membership(school_id,subject),
    foreign key (school_id, role_id) references school_role(school_id,id),
    primary key (school_id, subject, role_id)
);
create table student (
    school_id uuid not null references school(id),
    id uuid not null,
    student_number varchar(40) not null,
    display_name varchar(160) not null,
    created_at timestamptz not null default now(),
    primary key (school_id,id),
    unique (school_id,student_number)
);
create index student_directory on student(school_id,student_number,id);
create table audit_event (
    id uuid primary key,
    school_id uuid not null references school(id),
    actor_subject varchar(255) not null,
    action varchar(80) not null,
    resource_id uuid not null,
    occurred_at timestamptz not null default now()
);
alter table student enable row level security;
alter table student force row level security;
alter table audit_event enable row level security;
alter table audit_event force row level security;
create policy student_read on student for select using
    (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid);
create policy student_create on student for insert with check
    (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid);
create policy audit_append on audit_event for insert with check
    (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select on school,school_membership,school_role,role_permission,membership_role to edu_app;
grant select,insert on student to edu_app;
grant insert on audit_event to edu_app;
