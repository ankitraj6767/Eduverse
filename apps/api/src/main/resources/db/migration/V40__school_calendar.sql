insert into school_module_catalog(module_key,default_enabled) values('calendar',true);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('calendar.read','School calendar','View school calendar drafts and events',true),
 ('calendar.manage','School calendar','Manage and publish school calendar events and closures',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i
    cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in ('calendar.read','calendar.manage')
    on conflict do nothing;
 end loop;
end $$;
create table school_calendar_event (
 school_id uuid not null,
 id uuid not null,
 year_id uuid not null,
 class_id uuid,
 title varchar(120) not null,
 event_kind varchar(16) not null check(event_kind in ('EVENT','CLOSURE')),
 starts_on date not null,
 ends_on date not null check(ends_on>=starts_on),
 state varchar(12) not null default 'DRAFT' check(state in ('DRAFT','PUBLISHED','CANCELLED')),
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 primary key(school_id,id),
 foreign key(school_id,year_id) references academic_year(school_id,id),
 foreign key(school_id,year_id,class_id) references academic_class(school_id,year_id,id)
);
create index calendar_event_period on school_calendar_event(school_id,year_id,starts_on,ends_on) where state='PUBLISHED';
alter table school_calendar_event enable row level security;
alter table school_calendar_event force row level security;
create policy calendar_event_scope on school_calendar_event
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on school_calendar_event to edu_app;
grant update(state,revision) on school_calendar_event to edu_app;
