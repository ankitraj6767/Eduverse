alter table role_permission drop constraint role_permission_permission_check;
alter table role_permission add constraint role_permission_permission_check
    check (permission in ('students.read','students.create','students.update','schools.brand.configure',
        'schools.roles.manage','academics.read','academics.manage','attendance.read','attendance.manage'));

alter table student add column revision bigint not null default 0 check (revision between 0 and 9007199254740991);
create policy student_revise on student for update
    using (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant update(display_name,revision) on student to edu_app;
alter table audit_event add column student_record_revision bigint;
