create table permission_catalog (
    permission varchar(80) primary key,
    group_name varchar(80) not null,
    label varchar(100) not null,
    delegable boolean not null
);
insert into permission_catalog(permission,group_name,label,delegable) values
    ('schools.roles.manage','School administration','Manage school roles',false),
    ('schools.brand.configure','School administration','Configure school branding',true),
    ('schools.modules.manage','School administration','Manage optional school modules',true),
    ('students.read','Students and families','View school student records',true),
    ('students.create','Students and families','Register students',true),
    ('students.update','Students and families','Edit student display names',true),
    ('students.guardians.manage','Students and families','Manage verified guardian access',true),
    ('academics.read','Academics','View school academic records',true),
    ('academics.manage','Academics','Configure curriculum and placements',true),
    ('academics.class-staff.manage','Academics','Assign staff to classrooms',true),
    ('attendance.read','Attendance','View school-wide attendance',true),
    ('attendance.manage','Attendance','Mark school-wide attendance',true),
    ('admissions.read','Admissions','View school admissions cases',true),
    ('admissions.configure','Admissions','Configure pipelines and public forms',true),
    ('admissions.intake','Admissions','Open internal admissions cases',true),
    ('admissions.transition','Admissions','Move admission cases between stages',true),
    ('admissions.decide','Admissions','Record terminal admission decisions',true),
    ('admissions.enroll','Admissions','Enroll approved applicants',true),
    ('admissions.documents.manage','Admissions','Manage admission document status',true),
    ('fees.read','Fees','View school fees and invoices',true),
    ('fees.manage','Fees','Configure school fee plans',true),
    ('fees.issue','Fees','Prepare and issue school fee invoices',true);
grant select on permission_catalog to edu_app;
alter table role_permission drop constraint role_permission_permission_check;
alter table role_permission add constraint role_permission_catalog_key
    foreign key(permission) references permission_catalog(permission);

-- Restore missing feature grants on protected owner roles created by earlier versions.
-- SELECT and DML stay scoped even when the migration owner is subject to forced RLS.
do $$
declare tenant uuid;
begin
    for tenant in select id from school loop
        perform set_config('eduverse.school_id',tenant::text,true);
        insert into role_permission(school_id,role_id,permission)
        select distinct tenant,i.bootstrap_owner_role_id,p.permission
        from school_member_invite i cross join permission_catalog p
        where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.delegable
        on conflict do nothing;
    end loop;
end $$;

drop policy permission_insert on role_permission;
drop policy permission_delete on role_permission;
create policy permission_insert on role_permission for insert with check
    (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid
      and exists (select 1 from permission_catalog p where p.permission=role_permission.permission and p.delegable));
create policy permission_delete on role_permission for delete using
    (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid
      and exists (select 1 from permission_catalog p where p.permission=role_permission.permission and p.delegable));

drop policy membership_role_grant on membership_role;
drop policy membership_role_revoke on membership_role;
create policy membership_role_grant on membership_role for insert with check
    (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid
     and not exists (select 1 from role_permission p join permission_catalog c on c.permission=p.permission
          where p.school_id=membership_role.school_id and p.role_id=membership_role.role_id and not c.delegable));
create policy membership_role_revoke on membership_role for delete using
    (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid
     and not exists (select 1 from role_permission p join permission_catalog c on c.permission=p.permission
          where p.school_id=membership_role.school_id and p.role_id=membership_role.role_id and not c.delegable));
