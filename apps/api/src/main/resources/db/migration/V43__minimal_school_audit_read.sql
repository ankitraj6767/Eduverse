insert into permission_catalog(permission,group_name,label,delegable)
values ('audit.events.read','School audit','View the school’s minimal audit timeline',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,'audit.events.read' from school_member_invite i
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null
    on conflict do nothing;
 end loop;
end $$;
create policy audit_tenant_read on audit_event for select using
 (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
-- Keep actor subjects, pupil data and resource references unavailable to the
-- restricted runtime read path. Existing append grants are unchanged.
grant select(id,school_id,action,occurred_at) on audit_event to edu_app;
create index audit_event_tenant_window on audit_event(school_id,occurred_at desc,id desc);
