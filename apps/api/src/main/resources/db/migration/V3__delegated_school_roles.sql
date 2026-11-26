alter table school_role add column revision bigint not null default 0 check (revision >= 0);
alter table role_permission drop constraint role_permission_permission_check;
alter table role_permission add constraint role_permission_permission_check check
    (permission in ('students.read','students.create','schools.brand.configure','schools.roles.manage'));

-- Reads support the membership/permissions resolver. Policy-protected writes additionally
-- require an application-level authorization and delegated-grant check.
alter table school_role enable row level security;
alter table school_role force row level security;
create policy role_resolution on school_role for select using (true);
create policy role_insert on school_role for insert with check
    (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid);
create policy role_update on school_role for update using
    (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid);

alter table role_permission enable row level security;
alter table role_permission force row level security;
create policy permission_resolution on role_permission for select using (true);
create policy permission_insert on role_permission for insert with check
    (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid
     and permission <> 'schools.roles.manage');
create policy permission_delete on role_permission for delete using
    (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid
     and permission <> 'schools.roles.manage');
grant insert on school_role,role_permission to edu_app;
grant update (label,revision) on school_role to edu_app;
grant delete on role_permission to edu_app;
