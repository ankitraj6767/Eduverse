insert into permission_catalog(permission,group_name,label,delegable) values
 ('transport.assignments.manage','Transport','Assign learners to an exact published transport stop',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission='transport.assignments.manage'
    on conflict do nothing;
 end loop;
end $$;
create table transport_assignment (
 school_id uuid not null,
 id uuid not null,
 student_id uuid not null,
 route_id uuid not null,
 stop_id uuid not null,
 assigned_on date not null,
 assigned_at timestamptz not null default now(),
 revoked_at timestamptz,
 primary key(school_id,id),
 foreign key(school_id,student_id) references student(school_id,id),
 foreign key(school_id,route_id,stop_id) references transport_stop(school_id,route_id,id),
 check(revoked_at is null or revoked_at>=assigned_at)
);
create unique index transport_one_active_assignment on transport_assignment(school_id,student_id) where revoked_at is null;
create index transport_active_route_assignments on transport_assignment(school_id,route_id,id) where revoked_at is null;
alter table transport_assignment enable row level security;
alter table transport_assignment force row level security;
create policy transport_assignment_tenant on transport_assignment
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on transport_assignment to edu_app;
grant update(revoked_at) on transport_assignment to edu_app;
