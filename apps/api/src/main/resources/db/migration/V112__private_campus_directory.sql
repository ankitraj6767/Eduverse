-- School-owned location catalogue only. No campus grants, default locations,
-- or changes to other domain rows or their school-level access.
insert into school_module_catalog(module_key,default_enabled) values ('campuses',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('campuses.directory.read','Campuses','Read the private school campus catalogue',true),
 ('campuses.directory.manage','Campuses','Register, rename and retire school catalogue campuses',true);

-- Use the existing explicit provisioning relationship; role names and ordinary
-- school roles confer nothing. Future provisioned owner roles use the catalog.
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission
    from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null
      and p.permission in ('campuses.directory.read','campuses.directory.manage')
    on conflict do nothing;
 end loop;
end $$;

create table school_campus (
 school_id uuid not null references school(id),
 id uuid not null,
 code varchar(32) not null check(code ~ '^[A-Z0-9][A-Z0-9_-]{0,31}$'),
 label varchar(100) not null check(length(trim(label)) between 1 and 100 and label !~ '[[:cntrl:]<>]'),
 state varchar(12) not null default 'ACTIVE' check(state in ('ACTIVE','RETIRED')),
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 primary key(school_id,id),
 unique(school_id,code)
);

alter table school_campus enable row level security;
alter table school_campus force row level security;
create policy campus_school on school_campus
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select on school_campus to edu_app;
grant insert(school_id,id,code,label) on school_campus to edu_app;
grant update(label,state,revision) on school_campus to edu_app;

create function enforce_school_campus_transition() returns trigger language plpgsql as $$
begin
 if old.school_id<>new.school_id or old.id<>new.id or old.code<>new.code
    or old.state<>'ACTIVE' or new.revision<>old.revision+1
    or not ((new.state='ACTIVE' and new.label<>old.label)
       or (new.state='RETIRED' and new.label=old.label)) then
    raise exception 'Invalid campus transition' using errcode='23514';
 end if;
 return new;
end $$;
create trigger school_campus_terminal before update on school_campus
 for each row execute function enforce_school_campus_transition();
