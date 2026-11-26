insert into school_module_catalog(module_key,default_enabled) values('hostel',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('hostel.inventory.read','Hostel','Read active boarding buildings, rooms and beds',true),
 ('hostel.inventory.manage','Hostel','Manage boarding building, room and bed inventory',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in ('hostel.inventory.read','hostel.inventory.manage')
    on conflict do nothing;
 end loop;
end $$;
create table hostel_building (
 school_id uuid not null references school(id),
 id uuid not null,
 code varchar(32) not null check(code ~ '^[A-Z0-9][A-Z0-9_-]{0,31}$'),
 label varchar(120) not null check(length(trim(label))>0),
 active boolean not null default true,
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 primary key(school_id,id),
 unique(school_id,code)
);
create table hostel_room (
 school_id uuid not null,
 building_id uuid not null,
 id uuid not null,
 code varchar(32) not null check(code ~ '^[A-Z0-9][A-Z0-9_-]{0,31}$'),
 label varchar(120) not null check(length(trim(label))>0),
 floor_label varchar(40) not null check(length(trim(floor_label))>0),
 capacity integer not null check(capacity between 1 and 30),
 active boolean not null default true,
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 primary key(school_id,building_id,id),
 unique(school_id,building_id,code),
 foreign key(school_id,building_id) references hostel_building(school_id,id)
);
create table hostel_bed (
 school_id uuid not null,
 building_id uuid not null,
 room_id uuid not null,
 id uuid not null,
 code varchar(32) not null check(code ~ '^[A-Z0-9][A-Z0-9_-]{0,31}$'),
 active boolean not null default true,
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 primary key(school_id,building_id,room_id,id),
 unique(school_id,building_id,room_id,code),
 foreign key(school_id,building_id,room_id) references hostel_room(school_id,building_id,id)
);
-- Fast active-capacity count and active-only keyset for exact room ancestry.
create index hostel_bed_active_page on hostel_bed(school_id,building_id,room_id,id) where active;

do $$
declare entity text;
begin
 foreach entity in array array['hostel_building','hostel_room','hostel_bed'] loop
    execute format('alter table %I enable row level security',entity);
    execute format('alter table %I force row level security',entity);
    execute format('create policy hostel_tenant on %I using (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid) with check (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid)',entity);
 end loop;
end $$;
grant select,insert on hostel_building,hostel_room,hostel_bed to edu_app;
grant update(label,active,revision) on hostel_building to edu_app;
grant update(label,floor_label,capacity,active,revision) on hostel_room to edu_app;
grant update(active,revision) on hostel_bed to edu_app;
