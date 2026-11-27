insert into school_module_catalog(module_key,default_enabled) values('academic_rollover',false);
insert into permission_catalog(permission,group_name,label,delegable)
 values('academic_rollover.preview','Academic rollover','Preview exact student promotions without changing enrollment',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,'academic_rollover.preview' from school_member_invite i
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null on conflict do nothing;
 end loop;
end $$;
