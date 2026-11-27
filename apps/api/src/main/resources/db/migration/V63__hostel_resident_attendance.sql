insert into permission_catalog(permission,group_name,label,delegable) values
 ('hostel.attendance.read','Hostel','Read exact room roll calls and historic attendance marks',true),
 ('hostel.attendance.manage','Hostel','Record one school-day attendance mark for an active allocation',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in ('hostel.attendance.read','hostel.attendance.manage')
    on conflict do nothing;
 end loop;
end $$;
alter table hostel_allocation add constraint hostel_allocation_attendance_identity
 unique(school_id,id,student_id,building_id,room_id,bed_id);
create table hostel_resident_attendance (
 school_id uuid not null,
 id uuid not null,
 allocation_id uuid not null,
 student_id uuid not null,
 building_id uuid not null,
 room_id uuid not null,
 bed_id uuid not null,
 attendance_day date not null,
 status varchar(8) not null check(status in ('PRESENT','ABSENT')),
 actor_subject varchar(255) not null,
 operation_id uuid not null,
 recorded_at timestamptz not null default clock_timestamp(),
 primary key(school_id,id),
 unique(school_id,student_id,attendance_day),
 unique(school_id,allocation_id,operation_id),
 foreign key(school_id,allocation_id,student_id,building_id,room_id,bed_id)
   references hostel_allocation(school_id,id,student_id,building_id,room_id,bed_id),
 foreign key(school_id,actor_subject) references school_membership(school_id,subject)
);
create index hostel_attendance_room_day_page
 on hostel_resident_attendance(school_id,building_id,room_id,attendance_day,allocation_id);
alter table hostel_resident_attendance enable row level security;
alter table hostel_resident_attendance force row level security;
create policy hostel_attendance_tenant on hostel_resident_attendance
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on hostel_resident_attendance to edu_app;
