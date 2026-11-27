insert into school_module_catalog(module_key,default_enabled) values('leave',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('leave.categories.manage','Staff leave','Configure school leave categories',true),
 ('leave.request','Staff leave','Request leave only for the signed-in staff member',true),
 ('leave.review','Staff leave','Review another staff member’s exact pending leave request',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in ('leave.categories.manage','leave.request','leave.review')
    on conflict do nothing;
 end loop;
end $$;
create table school_leave_category (
 school_id uuid not null references school(id),
 id uuid not null,
 code varchar(32) not null check(code ~ '^[A-Z0-9][A-Z0-9_-]{0,31}$'),
 label varchar(120) not null check(length(trim(label))>0),
 enabled boolean not null default true,
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 primary key(school_id,id),
 unique(school_id,code)
);
create table school_staff_leave (
 school_id uuid not null,
 id uuid not null,
 staff_subject varchar(255) not null,
 staff_label varchar(120) not null check(length(trim(staff_label))>0),
 operation_id uuid not null,
 category_id uuid not null,
 category_label varchar(120) not null,
 starts_on date not null,
 ends_on date not null,
 title varchar(120) not null check(length(trim(title))>0),
 state varchar(12) not null default 'PENDING' check(state in ('PENDING','APPROVED','REJECTED','WITHDRAWN')),
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 created_at timestamptz not null default clock_timestamp(),
 reviewed_at timestamptz,
 reviewer_subject varchar(255),
 primary key(school_id,id),
 unique(school_id,staff_subject,operation_id),
 foreign key(school_id,staff_subject) references school_membership(school_id,subject),
 foreign key(school_id,category_id) references school_leave_category(school_id,id),
 foreign key(school_id,reviewer_subject) references school_membership(school_id,subject),
 check(ends_on-starts_on between 0 and 29),
 check((state in ('APPROVED','REJECTED'))=(reviewer_subject is not null)),
 check((reviewed_at is null)=(reviewer_subject is null)),
 check(reviewer_subject is null or reviewer_subject<>staff_subject)
);
create index staff_leave_active_window on school_staff_leave(school_id,staff_subject,starts_on,ends_on) where state in ('PENDING','APPROVED');
create index staff_leave_pending_queue on school_staff_leave(school_id,id) where state='PENDING';
do $$
declare entity text;
begin
 foreach entity in array array['school_leave_category','school_staff_leave'] loop
    execute format('alter table %I enable row level security',entity);
    execute format('alter table %I force row level security',entity);
    execute format('create policy staff_leave_tenant on %I using (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid) with check (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid)',entity);
 end loop;
end $$;
grant select,insert on school_leave_category,school_staff_leave to edu_app;
grant update(label,enabled,revision) on school_leave_category to edu_app;
grant update(state,revision,reviewed_at,reviewer_subject) on school_staff_leave to edu_app;
