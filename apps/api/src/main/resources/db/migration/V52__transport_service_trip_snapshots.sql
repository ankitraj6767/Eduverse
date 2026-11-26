insert into permission_catalog(permission,group_name,label,delegable) values
 ('transport.trips.manage','Transport','Plan and operate school trips across published routes',true),
 ('transport.trips.assigned','Transport','Operate trips only on exactly assigned routes',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in ('transport.trips.manage','transport.trips.assigned')
    on conflict do nothing;
 end loop;
end $$;
alter table transport_assignment add constraint transport_assignment_snapshot_identity unique(school_id,student_id,route_id,stop_id,id);
create table transport_trip (
 school_id uuid not null,
 route_id uuid not null,
 id uuid not null,
 service_on date not null,
 direction varchar(12) not null check(direction in ('PICKUP','DROP_OFF')),
 state varchar(12) not null default 'READY' check(state in ('READY','STARTED','ENDED','CANCELLED')),
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 started_at timestamptz,
 closed_at timestamptz,
 primary key(school_id,route_id,id),
 unique(school_id,route_id,service_on,direction),
 foreign key(school_id,route_id) references transport_route(school_id,id),
 check((state in ('READY','STARTED'))=(closed_at is null)),
 check(state not in ('STARTED','ENDED') or started_at is not null),
 check(state<>'READY' or started_at is null),
 check(closed_at is null or started_at is null or started_at<=closed_at)
);
create index transport_trip_by_route on transport_trip(school_id,route_id,service_on,id);
create table transport_trip_rider (
 school_id uuid not null,
 route_id uuid not null,
 trip_id uuid not null,
 student_id uuid not null,
 stop_id uuid not null,
 assignment_id uuid not null,
 mark varchar(16) not null default 'UNMARKED' check(mark in ('UNMARKED','BOARDED','ABSENT','DROPPED_OFF')),
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 primary key(school_id,route_id,trip_id,student_id),
 foreign key(school_id,route_id,trip_id) references transport_trip(school_id,route_id,id),
 foreign key(school_id,student_id,route_id,stop_id,assignment_id)
    references transport_assignment(school_id,student_id,route_id,stop_id,id)
);
create index transport_rider_private_lookup on transport_trip_rider(school_id,student_id,route_id,trip_id);
do $$
declare entity text;
begin
 foreach entity in array array['transport_trip','transport_trip_rider'] loop
    execute format('alter table %I enable row level security',entity);
    execute format('alter table %I force row level security',entity);
    execute format('create policy transport_tenant on %I using (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid) with check (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid)',entity);
 end loop;
end $$;
grant select,insert on transport_trip,transport_trip_rider to edu_app;
grant update(state,revision,started_at,closed_at) on transport_trip to edu_app;
grant update(mark,revision) on transport_trip_rider to edu_app;
