insert into school_module_catalog(module_key,default_enabled) values('helpdesk',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('helpdesk.categories.manage','Helpdesk','Configure published support categories',true),
 ('helpdesk.queue.read','Helpdesk','Read the authorized school support queue',true),
 ('helpdesk.queue.manage','Helpdesk','Claim an exact support ticket and record its resolution',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in ('helpdesk.categories.manage','helpdesk.queue.read','helpdesk.queue.manage')
    on conflict do nothing;
 end loop;
end $$;
create table helpdesk_category (
 school_id uuid not null references school(id),
 id uuid not null,
 code varchar(32) not null check(code ~ '^[A-Z0-9][A-Z0-9_-]{0,31}$'),
 label varchar(120) not null check(length(trim(label))>0),
 enabled boolean not null default true,
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 primary key(school_id,id),
 unique(school_id,code)
);
create table helpdesk_ticket (
 school_id uuid not null,
 id uuid not null,
 creator_subject varchar(255) not null,
 operation_id uuid,
 category_id uuid not null,
 category_label varchar(120) not null,
 title varchar(160) not null check(length(trim(title))>0),
 body varchar(5000) not null check(length(trim(body))>0),
 state varchar(16) not null default 'OPEN' check(state in ('OPEN','IN_PROGRESS','RESOLVED','CANCELLED')),
 assigned_subject varchar(255),
 resolution varchar(2400),
 created_at timestamptz not null default clock_timestamp(),
 closed_at timestamptz,
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 primary key(school_id,id),
 foreign key(school_id,creator_subject) references school_membership(school_id,subject),
 foreign key(school_id,assigned_subject) references school_membership(school_id,subject),
 foreign key(school_id,category_id) references helpdesk_category(school_id,id),
 check(state!='OPEN' or assigned_subject is null),
 check(state not in ('IN_PROGRESS','RESOLVED') or assigned_subject is not null),
 check((state='RESOLVED')=(resolution is not null)),
 check((state in ('OPEN','IN_PROGRESS'))=(closed_at is null)),
 check(closed_at is null or closed_at>=created_at)
);
-- Caller-supplied key is private and scoped to the exact creator.
create unique index helpdesk_unique_operation on helpdesk_ticket(school_id,creator_subject,operation_id)
 where operation_id is not null;
create index helpdesk_creator_tickets on helpdesk_ticket(school_id,creator_subject,id);
create index helpdesk_queue_state_page on helpdesk_ticket(school_id,state,id);
do $$
declare entity text;
begin
 foreach entity in array array['helpdesk_category','helpdesk_ticket'] loop
    execute format('alter table %I enable row level security',entity);
    execute format('alter table %I force row level security',entity);
    execute format('create policy helpdesk_tenant on %I using (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid) with check (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid)',entity);
 end loop;
end $$;
grant select,insert on helpdesk_category,helpdesk_ticket to edu_app;
grant update(label,enabled,revision) on helpdesk_category to edu_app;
grant update(state,assigned_subject,resolution,closed_at,revision) on helpdesk_ticket to edu_app;
