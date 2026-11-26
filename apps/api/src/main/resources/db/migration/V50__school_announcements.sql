insert into school_module_catalog(module_key,default_enabled) values('announcements',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('announcements.read','Announcements','Read permitted published notices and review queues',true),
 ('announcements.manage','Announcements','Draft, publish and withdraw authorized in-app notices',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in ('announcements.read','announcements.manage')
    on conflict do nothing;
 end loop;
end $$;
create table school_announcement (
 school_id uuid not null references school(id),
 id uuid not null,
 year_id uuid,
 class_id uuid,
 title varchar(160) not null check(length(trim(title))>0),
 body varchar(8000) not null check(length(trim(body))>0),
 state varchar(12) not null default 'DRAFT' check(state in ('DRAFT','PUBLISHED','WITHDRAWN')),
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 published_at timestamptz,
 primary key(school_id,id),
 foreign key(school_id,year_id,class_id) references academic_class(school_id,year_id,id),
 check((year_id is null)=(class_id is null)),
 check((state='DRAFT')=(published_at is null))
);
create index announcement_school_page on school_announcement(school_id,id) where class_id is null;
create index announcement_class_page on school_announcement(school_id,year_id,class_id,id) where class_id is not null;
alter table school_announcement enable row level security;
alter table school_announcement force row level security;
create policy announcement_tenant on school_announcement
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on school_announcement to edu_app;
grant update(title,body,state,revision,published_at) on school_announcement to edu_app;
