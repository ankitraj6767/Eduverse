insert into school_module_catalog(module_key,default_enabled) values('event_registration',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('event_registration.capacity.read','School events','Read exact published event capacity totals',true),
 ('event_registration.capacity.manage','School events','Configure event registration windows and seat limits',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in (
      'event_registration.capacity.read','event_registration.capacity.manage')
    on conflict do nothing;
 end loop;
end $$;
create table school_event_seat_config (
 school_id uuid not null,
 event_id uuid not null,
 capacity int not null check(capacity between 1 and 1000),
 opens_on date not null,
 closes_on date not null check(closes_on>=opens_on and closes_on-opens_on<90),
 enabled boolean not null,
 revision bigint not null check(revision between 1 and 9007199254740991),
 primary key(school_id,event_id),
 foreign key(school_id,event_id) references school_calendar_event(school_id,id)
);
create table school_event_registration_seat (
 school_id uuid not null,
 event_id uuid not null,
 id uuid not null,
 student_id uuid not null,
 actor_subject varchar(255) not null,
 linked_at timestamptz not null,
 operation_id uuid not null,
 state varchar(12) not null default 'REGISTERED' check(state in ('REGISTERED','CANCELLED')),
 revision bigint not null default 0,
 registered_at timestamptz not null,
 cancelled_at timestamptz,
 primary key(school_id,event_id,id),
 unique(school_id,event_id,operation_id),
 foreign key(school_id,event_id) references school_event_seat_config(school_id,event_id),
 foreign key(school_id,student_id) references student(school_id,id),
 foreign key(school_id,actor_subject) references school_membership(school_id,subject),
 check((state='REGISTERED' and revision=0 and cancelled_at is null) or
       (state='CANCELLED' and revision=1 and cancelled_at is not null))
);
create unique index one_event_seat_per_learner on school_event_registration_seat(school_id,event_id,student_id) where state='REGISTERED';
create index school_event_registration_own on school_event_registration_seat(school_id,event_id,student_id,registered_at desc,id);
alter table school_event_seat_config enable row level security;
alter table school_event_seat_config force row level security;
alter table school_event_registration_seat enable row level security;
alter table school_event_registration_seat force row level security;
create policy school_event_seat_config_tenant on school_event_seat_config
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
create policy school_event_registration_tenant on school_event_registration_seat
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on school_event_seat_config,school_event_registration_seat to edu_app;
grant update(capacity,opens_on,closes_on,enabled,revision) on school_event_seat_config to edu_app;
grant update(state,revision,cancelled_at) on school_event_registration_seat to edu_app;
