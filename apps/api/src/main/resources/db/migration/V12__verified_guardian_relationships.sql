alter table role_permission drop constraint role_permission_permission_check;
alter table role_permission add constraint role_permission_permission_check
    check (permission in ('students.read','students.create','students.update','students.guardians.manage',
        'schools.brand.configure','schools.roles.manage','schools.modules.manage','academics.read','academics.manage',
        'academics.class-staff.manage','attendance.read','attendance.manage'));

alter table school_member_invite add column guardian_student_id uuid,
    add constraint invitation_guardian_student foreign key (school_id,guardian_student_id)
        references student(school_id,id);
create table guardian_relationship (
    school_id uuid not null,
    student_id uuid not null,
    subject varchar(255) not null,
    verified_at timestamptz not null default now(),
    revoked_at timestamptz,
    primary key(school_id,student_id,subject),
    foreign key(school_id,student_id) references student(school_id,id),
    foreign key(school_id,subject) references school_membership(school_id,subject)
);
create index guardian_relationship_by_subject on guardian_relationship(subject,school_id,student_id)
    where revoked_at is null;
alter table guardian_relationship enable row level security;
alter table guardian_relationship force row level security;
create policy guardian_access on guardian_relationship for all using
    (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on guardian_relationship to edu_app;
grant update(revoked_at) on guardian_relationship to edu_app;
