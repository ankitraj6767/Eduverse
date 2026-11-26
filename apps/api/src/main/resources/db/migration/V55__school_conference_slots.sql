insert into school_module_catalog(module_key,default_enabled) values('conferences',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('conferences.slots.manage','Conferences','Plan meetings for eligible educators and exact classes',true),
 ('conferences.slots.assigned','Conferences','Plan own meetings within actively assigned classes',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in ('conferences.slots.manage','conferences.slots.assigned')
    on conflict do nothing;
 end loop;
end $$;
create table school_conference_slot (
 school_id uuid not null,
 year_id uuid not null,
 class_id uuid not null,
 id uuid not null,
 facilitator_subject varchar(255) not null,
 facilitator_label varchar(120) not null check(length(trim(facilitator_label))>0),
 label varchar(120) not null check(length(trim(label))>0),
 timezone varchar(64) not null,
 service_on date not null,
 starts_at timestamptz not null,
 ends_at timestamptz not null,
 state varchar(12) not null default 'OPEN' check(state in ('OPEN','CANCELLED')),
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 primary key(school_id,id),
 foreign key(school_id,year_id,class_id) references academic_class(school_id,year_id,id),
 foreign key(school_id,facilitator_subject) references school_membership(school_id,subject),
 check(ends_at-starts_at between interval '10 minutes' and interval '60 minutes')
);
create index conferences_available_by_class on school_conference_slot(school_id,year_id,class_id,starts_at,id) where state='OPEN';
create index conferences_busy_facilitator on school_conference_slot(school_id,facilitator_subject,starts_at,ends_at) where state='OPEN';
create table school_conference_booking (
 school_id uuid not null,
 id uuid not null,
 slot_id uuid not null,
 student_id uuid not null,
 guardian_subject varchar(255) not null,
 booked_at timestamptz not null default now(),
 cancelled_at timestamptz,
 cancelled_by varchar(255),
 primary key(school_id,id),
 foreign key(school_id,slot_id) references school_conference_slot(school_id,id),
 foreign key(school_id,student_id) references student(school_id,id),
 foreign key(school_id,guardian_subject) references school_membership(school_id,subject),
 check((cancelled_at is null)=(cancelled_by is null)),
 check(cancelled_at is null or cancelled_at>=booked_at)
);
create unique index conference_slot_booked_once on school_conference_booking(school_id,slot_id) where cancelled_at is null;
create index conference_booked_guardian on school_conference_booking(school_id,guardian_subject,student_id,slot_id) where cancelled_at is null;
do $$
declare entity text;
begin
 foreach entity in array array['school_conference_slot','school_conference_booking'] loop
    execute format('alter table %I enable row level security',entity);
    execute format('alter table %I force row level security',entity);
    execute format('create policy conference_tenant on %I using (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid) with check (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid)',entity);
 end loop;
end $$;
grant select,insert on school_conference_slot,school_conference_booking to edu_app;
grant update(state,revision) on school_conference_slot to edu_app;
grant update(cancelled_at,cancelled_by) on school_conference_booking to edu_app;
