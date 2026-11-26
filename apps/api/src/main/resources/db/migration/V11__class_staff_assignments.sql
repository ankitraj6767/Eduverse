alter table role_permission drop constraint role_permission_permission_check;
alter table role_permission add constraint role_permission_permission_check
    check (permission in ('students.read','students.create','students.update','schools.brand.configure',
        'schools.roles.manage','schools.modules.manage','academics.read','academics.manage',
        'academics.class-staff.manage','attendance.read','attendance.manage'));

create table class_staff (
    school_id uuid not null,
    year_id uuid not null,
    class_id uuid not null,
    subject varchar(255) not null,
    can_mark_attendance boolean not null,
    primary key(school_id,year_id,class_id,subject),
    foreign key (school_id,year_id,class_id) references academic_class(school_id,year_id,id),
    foreign key (school_id,subject) references school_membership(school_id,subject)
);
create index class_staff_by_member on class_staff(school_id, subject, year_id, class_id);
alter table class_staff enable row level security;
alter table class_staff force row level security;
create policy class_staff_access on class_staff for all using
    (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert,delete on class_staff to edu_app;
grant update(can_mark_attendance) on class_staff to edu_app;
