insert into school_module_catalog(module_key,default_enabled) values('analytics',false);
insert into permission_catalog(permission,group_name,label,delegable)
 values('analytics.overview.read','Analytics','View aggregate school indicators within existing module permissions',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission='analytics.overview.read'
    on conflict do nothing;
 end loop;
end $$;
create index attendance_school_date_overview on class_attendance(school_id,session_date,status);
create index library_open_due_overview on library_loan(school_id,due_on) where returned_at is null;
