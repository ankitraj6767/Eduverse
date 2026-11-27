insert into school_module_catalog(module_key,default_enabled) values('facilities',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('facilities.catalog.read','Facilities','Read the school facility catalogue',true),
 ('facilities.catalog.manage','Facilities','Configure school facilities and categories',true),
 ('facilities.reservations.read','Facilities','Read exact facility schedules',true),
 ('facilities.reservations.book','Facilities','Book facilities and cancel own upcoming reservations',true),
 ('facilities.reservations.manage','Facilities','Cancel any exact upcoming facility reservation',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in (
      'facilities.catalog.read','facilities.catalog.manage','facilities.reservations.read',
      'facilities.reservations.book','facilities.reservations.manage')
    on conflict do nothing;
 end loop;
end $$;
create table school_facility_category (
 school_id uuid not null references school(id),
 id uuid not null,
 code varchar(32) not null check(code ~ '^[A-Z0-9][A-Z0-9_-]{0,31}$'),
 label varchar(120) not null check(length(trim(label))>0),
 enabled boolean not null default true,
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 primary key(school_id,id),
 unique(school_id,code)
);
create table school_facility (
 school_id uuid not null,
 category_id uuid not null,
 id uuid not null,
 code varchar(40) not null check(code ~ '^[A-Z0-9][A-Z0-9._-]{0,39}$'),
 label varchar(120) not null check(length(trim(label))>0),
 capacity int not null check(capacity between 1 and 10000),
 state varchar(12) not null default 'AVAILABLE' check(state in ('AVAILABLE','UNAVAILABLE','RETIRED')),
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 primary key(school_id,category_id,id),
 foreign key(school_id,category_id) references school_facility_category(school_id,id),
 unique(school_id,code)
);
create table school_facility_reservation (
 school_id uuid not null,
 category_id uuid not null,
 facility_id uuid not null,
 id uuid not null,
 operation_id uuid not null,
 owner_subject varchar(255) not null,
 starts_at timestamptz not null,
 ends_at timestamptz not null,
 timezone varchar(64) not null,
 starts_offset_seconds integer not null check(starts_offset_seconds between -64800 and 64800 and starts_offset_seconds%60=0),
 ends_offset_seconds integer not null check(ends_offset_seconds between -64800 and 64800 and ends_offset_seconds%60=0),
 state varchar(12) not null default 'BOOKED' check(state in ('BOOKED','CANCELLED')),
 revision bigint not null default 0,
 primary key(school_id,category_id,facility_id,id),
 foreign key(school_id,category_id,facility_id) references school_facility(school_id,category_id,id),
 foreign key(school_id,owner_subject) references school_membership(school_id,subject),
 unique(school_id,category_id,facility_id,operation_id),
 check(ends_at-starts_at between interval '15 minutes' and interval '8 hours'),
 check((state='BOOKED' and revision=0) or (state='CANCELLED' and revision=1))
);
create index school_facility_booked_window on school_facility_reservation(school_id,category_id,facility_id,starts_at,ends_at)
 where state='BOOKED';
create index school_facility_schedule_window on school_facility_reservation(school_id,category_id,facility_id,starts_at,id);
alter table school_facility_category enable row level security;
alter table school_facility_category force row level security;
alter table school_facility enable row level security;
alter table school_facility force row level security;
alter table school_facility_reservation enable row level security;
alter table school_facility_reservation force row level security;
create policy facility_category_tenant on school_facility_category
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
create policy facility_tenant on school_facility
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
create policy facility_reservation_tenant on school_facility_reservation
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on school_facility_category,school_facility,school_facility_reservation to edu_app;
grant update(label,enabled,revision) on school_facility_category to edu_app;
grant update(label,capacity,state,revision) on school_facility to edu_app;
grant update(state,revision) on school_facility_reservation to edu_app;
