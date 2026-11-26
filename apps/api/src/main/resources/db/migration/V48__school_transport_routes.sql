insert into school_module_catalog(module_key,default_enabled) values('transport',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('transport.routes.read','Transport','Read school transport route plans',true),
 ('transport.routes.manage','Transport','Author and publish school transport route plans',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in ('transport.routes.read','transport.routes.manage')
    on conflict do nothing;
 end loop;
end $$;
create table transport_route (
 school_id uuid not null references school(id),
 id uuid not null,
 code varchar(30) not null check(code ~ '^[A-Z0-9][A-Z0-9_-]{0,29}$'),
 label varchar(120) not null check(length(trim(label))>0),
 state varchar(12) not null default 'DRAFT' check(state in ('DRAFT','PUBLISHED','ARCHIVED')),
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 primary key(school_id,id),
 unique(school_id,code)
);
create table transport_stop (
 school_id uuid not null,
 route_id uuid not null,
 id uuid not null,
 position smallint not null check(position between 1 and 80),
 label varchar(120) not null check(length(trim(label))>0),
 pickup time(0),
 drop_off time(0),
 primary key(school_id,route_id,id),
 unique(school_id,route_id,position),
 foreign key(school_id,route_id) references transport_route(school_id,id),
 check(pickup is not null or drop_off is not null)
);
do $$
declare entity text;
begin
 foreach entity in array array['transport_route','transport_stop'] loop
    execute format('alter table %I enable row level security',entity);
    execute format('alter table %I force row level security',entity);
    execute format('create policy transport_tenant on %I using (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid) with check (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid)',entity);
 end loop;
end $$;
grant select,insert on transport_route,transport_stop to edu_app;
grant update(label,state,revision) on transport_route to edu_app;
grant update(label,pickup,drop_off) on transport_stop to edu_app;
