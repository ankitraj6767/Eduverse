insert into permission_catalog(permission,group_name,label,delegable) values
 ('facilities.maintenance.report','Facilities','Report physical facility issues and read own requests',true),
 ('facilities.maintenance.read','Facilities','Read exact facility maintenance triage queues',true),
 ('facilities.maintenance.manage','Facilities','Triage and resolve exact facility maintenance requests',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in (
      'facilities.maintenance.report','facilities.maintenance.read','facilities.maintenance.manage')
    on conflict do nothing;
 end loop;
end $$;

create table school_facility_maintenance (
 school_id uuid not null,
 category_id uuid not null,
 facility_id uuid not null,
 id uuid not null,
 operation_id uuid not null,
 reporter_subject varchar(255) not null,
 kind varchar(16) not null check(kind in ('LIGHTING','PLUMBING','HVAC','EQUIPMENT','FURNISHINGS','SURFACE','OTHER')),
 summary varchar(120) not null check(length(trim(summary))>0),
 state varchar(16) not null default 'OPEN' check(state in ('OPEN','TRIAGED','IN_PROGRESS','RESOLVED','DECLINED','CANCELLED')),
 revision bigint not null default 0 check(revision between 0 and 3),
 reported_at timestamptz not null,
 changed_at timestamptz not null,
 primary key(school_id,category_id,facility_id,id),
 unique(school_id,category_id,facility_id,operation_id),
 foreign key(school_id,category_id,facility_id) references school_facility(school_id,category_id,id),
 foreign key(school_id,reporter_subject) references school_membership(school_id,subject),
 check((state='OPEN' and revision=0) or (state in ('TRIAGED','CANCELLED') and revision=1) or
       (state='IN_PROGRESS' and revision=2) or (state='RESOLVED' and revision=3) or (state='DECLINED' and revision between 1 and 2))
);
create index facility_maintenance_own on school_facility_maintenance(school_id,category_id,facility_id,reporter_subject,id);
alter table school_facility_maintenance enable row level security;
alter table school_facility_maintenance force row level security;
create policy facility_maintenance_tenant on school_facility_maintenance
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on school_facility_maintenance to edu_app;
grant update(state,revision,changed_at) on school_facility_maintenance to edu_app;
