insert into permission_catalog(permission,group_name,label,delegable) values
 ('hostel.allocations.manage','Hostel','Allocate and release exact beds for eligible learners',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission='hostel.allocations.manage'
    on conflict do nothing;
 end loop;
end $$;
alter table hostel_bed add constraint hostel_bed_cursor_identity unique(school_id,id);
create table hostel_allocation (
 school_id uuid not null,
 id uuid not null,
 student_id uuid not null,
 building_id uuid not null,
 room_id uuid not null,
 bed_id uuid not null,
 allocated_on date not null,
 allocated_at timestamptz not null default now(),
 released_on date,
 released_at timestamptz,
 primary key(school_id,id),
 foreign key(school_id,student_id) references student(school_id,id),
 foreign key(school_id,building_id,room_id,bed_id) references hostel_bed(school_id,building_id,room_id,id),
 check((released_on is null)=(released_at is null)),
 check(released_on is null or released_on>=allocated_on),
 check(released_at is null or released_at>=allocated_at)
);
create unique index hostel_active_bed_once on hostel_allocation(school_id,building_id,room_id,bed_id) where released_at is null;
create unique index hostel_active_student_once on hostel_allocation(school_id,student_id) where released_at is null;
create index hostel_active_allocation_room on hostel_allocation(school_id,building_id,room_id,id) where released_at is null;
alter table hostel_allocation enable row level security;
alter table hostel_allocation force row level security;
create policy hostel_allocation_tenant on hostel_allocation
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on hostel_allocation to edu_app;
grant update(released_on,released_at) on hostel_allocation to edu_app;
