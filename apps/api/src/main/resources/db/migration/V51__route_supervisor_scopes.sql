insert into permission_catalog(permission,group_name,label,delegable) values
 ('transport.routes.assigned','Transport','Read only exactly assigned published routes',true),
 ('transport.supervisors.manage','Transport','Grant and revoke exact route supervisor access',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in ('transport.routes.assigned','transport.supervisors.manage')
    on conflict do nothing;
 end loop;
end $$;
create table transport_supervisor_grant (
 school_id uuid not null,
 route_id uuid not null,
 subject varchar(255) not null,
 id uuid not null,
 created_at timestamptz not null default now(),
 revoked_at timestamptz,
 primary key(school_id,route_id,id),
 foreign key(school_id,route_id) references transport_route(school_id,id),
 foreign key(school_id,subject) references school_membership(school_id,subject)
);
create unique index transport_one_active_supervisor_route on transport_supervisor_grant(school_id,route_id,subject) where revoked_at is null;
create index transport_supervisor_route_discovery on transport_supervisor_grant(school_id,subject,route_id) where revoked_at is null;
alter table transport_supervisor_grant enable row level security;
alter table transport_supervisor_grant force row level security;
create policy transport_supervisor_scope on transport_supervisor_grant
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on transport_supervisor_grant to edu_app;
grant update(revoked_at) on transport_supervisor_grant to edu_app;
