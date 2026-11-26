alter table role_permission drop constraint role_permission_permission_check;
alter table role_permission add constraint role_permission_permission_check
    check (permission in ('students.read','students.create','students.update','students.guardians.manage',
        'schools.brand.configure','schools.roles.manage','schools.modules.manage','academics.read','academics.manage',
        'academics.class-staff.manage','attendance.read','attendance.manage','admissions.read','admissions.configure',
        'admissions.intake','admissions.transition','admissions.decide','admissions.enroll'));

create table admission_enrollment (
    school_id uuid not null,
    case_id uuid not null,
    student_id uuid not null,
    enrolled_at timestamptz not null default now(),
    primary key (school_id,case_id),
    unique (school_id,student_id),
    foreign key (school_id,case_id) references admission_case(school_id,id),
    foreign key (school_id,student_id) references student(school_id,id)
);
alter table admission_enrollment enable row level security;
alter table admission_enrollment force row level security;
create policy school_admission_enrollment on admission_enrollment for all using
    (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on admission_enrollment to edu_app;
