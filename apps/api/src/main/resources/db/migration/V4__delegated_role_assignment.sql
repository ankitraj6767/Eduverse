alter table audit_event add column target_subject varchar(255);
alter table membership_role enable row level security;
alter table membership_role force row level security;
create policy membership_role_resolution on membership_role for select using (true);
create policy membership_role_grant on membership_role for insert with check
    (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid
     and not exists (select 1 from role_permission p
         where p.school_id=membership_role.school_id and p.role_id=membership_role.role_id
           and p.permission='schools.roles.manage'));
create policy membership_role_revoke on membership_role for delete using
    (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid
     and not exists (select 1 from role_permission p
         where p.school_id=membership_role.school_id and p.role_id=membership_role.role_id
           and p.permission='schools.roles.manage'));
grant insert,delete on membership_role to edu_app;
