alter table role_permission drop constraint role_permission_permission_check;
alter table role_permission add constraint role_permission_permission_check
    check (permission in ('students.read','students.create','schools.brand.configure','schools.roles.manage',
        'academics.read','academics.manage','attendance.read','attendance.manage'));

-- No existing role gains attendance permissions automatically.

alter table student_placement add constraint student_placement_class_identity
    unique (school_id,year_id,student_id,class_id);
create table class_attendance (
    school_id uuid not null,
    year_id uuid not null,
    class_id uuid not null,
    student_id uuid not null,
    session_date date not null,
    status varchar(16) not null check (status in ('PRESENT','ABSENT','LATE','EXCUSED')),
    revision bigint not null check (revision > 0),
    primary key (school_id,year_id,class_id,session_date,student_id),
    foreign key (school_id,year_id,student_id,class_id)
        references student_placement(school_id,year_id,student_id,class_id)
);
alter table class_attendance enable row level security;
alter table class_attendance force row level security;
create policy attendance_access on class_attendance for all using
    (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on class_attendance to edu_app;
grant update(status,revision) on class_attendance to edu_app;

alter table audit_event add column attendance_session_date date,
    add column attendance_status varchar(16), add column attendance_revision bigint;
